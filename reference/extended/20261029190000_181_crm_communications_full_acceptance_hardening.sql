-- ST-9-15 canonical full-acceptance hardening.
-- Closes internal integration/worker gaps found while reconciling 14B T2H-001..026.
-- No provider secrets/configuration and no new CRM/Communications SoR tables.

-- -----------------------------------------------------------------------------
-- Inbound Communications worker: verified webhook -> Party/prospect/conversation/message.
-- Dedupe exists at webhook and provider-message boundaries; contact resolution is
-- serialized by normalized contact to avoid concurrent duplicate provisional Party.
-- -----------------------------------------------------------------------------
create or replace function communications.worker_process_inbound_message(
  p_event_id uuid,
  p_normalized_contact text,
  p_display_contact text,
  p_provider_message_id text,
  p_message_type text,
  p_body_text text default null,
  p_provider_timestamp timestamptz default null,
  p_provider_thread_id text default null
)
returns table(
  party_id uuid,
  prospect_profile_id uuid,
  conversation_id uuid,
  message_id uuid,
  created_party boolean
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_event communications.webhook_events%rowtype;
  v_bu uuid;
  v_party uuid;
  v_prospect uuid;
  v_conversation uuid;
  v_message uuid;
  v_created boolean := false;
begin
  if nullif(btrim(p_normalized_contact),'') is null then raise exception 'INBOUND_CONTACT_REQUIRED'; end if;
  if nullif(btrim(p_provider_message_id),'') is null then raise exception 'INBOUND_PROVIDER_MESSAGE_ID_REQUIRED'; end if;

  select * into v_event
  from communications.webhook_events
  where id=p_event_id
  for update;

  if not found then raise exception 'WEBHOOK_EVENT_NOT_FOUND'; end if;
  if not v_event.signature_verified then raise exception 'WEBHOOK_SIGNATURE_NOT_VERIFIED'; end if;
  if v_event.status <> 'PROCESSING' then raise exception 'WEBHOOK_EVENT_NOT_PROCESSING'; end if;

  select ca.business_unit_id into v_bu
  from communications.channel_accounts ca
  where ca.id=v_event.channel_account_id and ca.status='ACTIVE';
  if v_bu is null then raise exception 'CHANNEL_ACCOUNT_NOT_ACTIVE'; end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('cypmbx:contact:' || btrim(p_normalized_contact),0)
  );

  select customer.resolve_party_id(cp.party_id) into v_party
  from customer.contact_points cp
  where cp.contact_type='PHONE'
    and cp.normalized_value=btrim(p_normalized_contact)
    and cp.status='ACTIVE'
  order by cp.is_primary desc,cp.created_at,cp.id
  limit 1;

  if v_party is null then
    v_party := extensions.gen_random_uuid();
    insert into customer.parties(id,party_type,display_name,status,metadata)
    values(v_party,'PERSON',coalesce(nullif(btrim(p_display_contact),''),btrim(p_normalized_contact)),'ACTIVE',
           jsonb_build_object('provisional',true,'source','COMMUNICATIONS_INBOUND'));
    insert into customer.contact_points(
      party_id,contact_type,normalized_value,display_value,is_primary,is_whatsapp,status,metadata
    ) values(
      v_party,'PHONE',btrim(p_normalized_contact),coalesce(nullif(btrim(p_display_contact),''),btrim(p_normalized_contact)),
      true,true,'ACTIVE',jsonb_build_object('source','COMMUNICATIONS_INBOUND')
    );
    v_created := true;
  end if;

  insert into crm.prospect_profiles(
    party_id,business_unit_id,status,first_seen_at,first_channel_account_id
  ) values(v_party,v_bu,'PROSPECT',coalesce(v_event.received_at,now()),v_event.channel_account_id)
  on conflict (party_id,business_unit_id) do update
    set updated_at=now()
  returning id into v_prospect;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('cypmbx:conversation:' || v_event.channel_account_id::text || ':' || v_party::text,0)
  );

  if nullif(btrim(p_provider_thread_id),'') is not null then
    select c.id into v_conversation
    from communications.conversations c
    where c.channel_account_id=v_event.channel_account_id
      and c.provider_thread_id=btrim(p_provider_thread_id)
      and c.status<>'ARCHIVED'
    order by c.opened_at desc,c.id desc
    limit 1;
  end if;

  if v_conversation is null then
    select c.id into v_conversation
    from communications.conversations c
    where c.channel_account_id=v_event.channel_account_id
      and c.customer_party_id=v_party
      and c.status in ('OPEN','PENDING')
    order by c.opened_at desc,c.id desc
    limit 1;
  end if;

  if v_conversation is null then
    insert into communications.conversations(
      channel_account_id,customer_party_id,business_unit_id,status,provider_thread_id,metadata
    ) values(
      v_event.channel_account_id,v_party,v_bu,'OPEN',nullif(btrim(p_provider_thread_id),''),
      jsonb_build_object('source','COMMUNICATIONS_INBOUND')
    ) returning id into v_conversation;
  end if;

  select m.id into v_message
  from communications.messages m
  where m.channel_account_id=v_event.channel_account_id
    and m.provider_message_id=btrim(p_provider_message_id)
  limit 1;

  if v_message is null then
    v_message := extensions.gen_random_uuid();
    insert into communications.messages(
      id,conversation_id,channel_account_id,sender_party_id,direction,message_type,
      body_text,provider_message_id,provider_timestamp,metadata
    ) values(
      v_message,v_conversation,v_event.channel_account_id,v_party,'INBOUND',p_message_type,
      p_body_text,btrim(p_provider_message_id),p_provider_timestamp,
      jsonb_build_object('source_event_id',p_event_id)
    )
    on conflict (channel_account_id,provider_message_id) where provider_message_id is not null do nothing;

    if not found then
      select m.id into v_message
      from communications.messages m
      where m.channel_account_id=v_event.channel_account_id
        and m.provider_message_id=btrim(p_provider_message_id);
    else
      update communications.conversations
         set last_message_at=now(),updated_at=now(),version_no=version_no+1
       where id=v_conversation;
      insert into events.outbox(
        event_type,schema_version,aggregate_domain,aggregate_type,aggregate_id,business_unit_id,
        idempotency_key,payload,status,attempts,next_attempt_at,occurred_at
      ) values(
        'communications.message.received',1,'COMMUNICATIONS','CONVERSATION',v_conversation,v_bu,
        'communications:inbound-message:' || v_message::text,
        jsonb_build_object('conversation_id',v_conversation,'message_id',v_message,'party_id',v_party,'source_event_id',p_event_id),
        'PENDING',0,now(),now()
      ) on conflict do nothing;
    end if;
  end if;

  update communications.webhook_events
     set status='PROCESSED',processed_at=now(),last_error=null
   where id=p_event_id;

  return query select v_party,v_prospect,v_conversation,v_message,v_created;
end;
$$;

-- -----------------------------------------------------------------------------
-- Outbound worker idempotency: one logical message per source event.
-- -----------------------------------------------------------------------------
create or replace function communications.worker_enqueue_outbound_message(
  p_event_id uuid,
  p_conversation_id uuid,
  p_message_type text,
  p_body_text text default null,
  p_metadata jsonb default '{}'::jsonb
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_inserted integer;
  v_message uuid;
  v_conversation communications.conversations%rowtype;
begin
  if p_event_id is null or p_conversation_id is null then raise exception 'OUTBOUND_EVENT_AND_CONVERSATION_REQUIRED'; end if;

  insert into events.inbox(consumer_name,event_id,status,received_at,attempts,metadata)
  values('communications.outbound-message',p_event_id,'PROCESSING',now(),1,
         jsonb_build_object('conversation_id',p_conversation_id))
  on conflict (consumer_name,event_id) do nothing;
  get diagnostics v_inserted=row_count;

  if v_inserted=0 then
    select nullif(i.metadata->>'message_id','')::uuid into v_message
    from events.inbox i
    where i.consumer_name='communications.outbound-message' and i.event_id=p_event_id;
    if v_message is null then raise exception 'OUTBOUND_EVENT_ALREADY_PROCESSING_OR_FAILED'; end if;
    return v_message;
  end if;

  select * into v_conversation from communications.conversations where id=p_conversation_id for update;
  if not found then raise exception 'OUTBOUND_CONVERSATION_NOT_FOUND'; end if;
  if v_conversation.status in ('CLOSED','ARCHIVED') then raise exception 'INVALID_STATE_TRANSITION'; end if;

  v_message:=extensions.gen_random_uuid();
  insert into communications.messages(
    id,conversation_id,channel_account_id,direction,message_type,body_text,metadata
  ) values(
    v_message,p_conversation_id,v_conversation.channel_account_id,'OUTBOUND',p_message_type,p_body_text,
    coalesce(p_metadata,'{}'::jsonb) || jsonb_build_object('source_event_id',p_event_id)
  );
  insert into communications.message_deliveries(message_id,delivery_status,metadata)
  values(v_message,'QUEUED',jsonb_build_object('source_event_id',p_event_id));
  update communications.conversations
     set last_message_at=now(),updated_at=now(),version_no=version_no+1
   where id=p_conversation_id;
  insert into events.outbox(
    event_type,schema_version,aggregate_domain,aggregate_type,aggregate_id,business_unit_id,
    idempotency_key,payload,status,attempts,next_attempt_at,occurred_at
  ) values(
    'communications.message.sent_requested',1,'COMMUNICATIONS','CONVERSATION',p_conversation_id,v_conversation.business_unit_id,
    'communications:outbound:' || p_event_id::text,
    jsonb_build_object('conversation_id',p_conversation_id,'message_id',v_message,'source_event_id',p_event_id),
    'PENDING',0,now(),now()
  ) on conflict do nothing;

  update events.inbox
     set status='PROCESSED',processed_at=now(),last_error=null,
         metadata=coalesce(metadata,'{}'::jsonb) || jsonb_build_object('message_id',v_message)
   where consumer_name='communications.outbound-message' and event_id=p_event_id;
  return v_message;
exception when others then
  update events.inbox
     set status='FAILED',last_error=left(sqlerrm,4000),attempts=greatest(attempts,1)
   where consumer_name='communications.outbound-message' and event_id=p_event_id;
  raise;
end;
$$;

-- -----------------------------------------------------------------------------
-- Assignment decision primitive. The orchestrator supplies People/capacity snapshots;
-- this function keeps exclusion semantics centralized and testable.
-- -----------------------------------------------------------------------------
create or replace function crm.worker_assignment_exclusion_codes(
  p_seller_active boolean,
  p_within_schedule boolean,
  p_on_leave boolean,
  p_suspended boolean,
  p_active_workload numeric,
  p_max_active_workload numeric
)
returns text[]
language sql
immutable
security definer
set search_path = ''
as $$
  select array_remove(array[
    case when not coalesce(p_seller_active,false) then 'SELLER_INACTIVE' end,
    case when not coalesce(p_within_schedule,false) then 'OUTSIDE_SCHEDULE' end,
    case when coalesce(p_on_leave,false) then 'ON_LEAVE' end,
    case when coalesce(p_suspended,false) then 'SUSPENDED' end,
    case when p_max_active_workload is not null and coalesce(p_active_workload,0) >= p_max_active_workload then 'OVER_CAPACITY' end
  ],null)::text[];
$$;

-- -----------------------------------------------------------------------------
-- Canonical stage guards used by the API command: product, next action, loss reason
-- including OTHER explanation, and Sales-link prerequisites.
-- -----------------------------------------------------------------------------
create or replace function crm.assert_opportunity_stage_requirements(
  p_opportunity_id uuid,
  p_stage_id uuid,
  p_reason_code text default null,
  p_reason_text text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_opp crm.opportunities%rowtype;
  v_stage crm.pipeline_stages%rowtype;
  v_reason crm.loss_reasons%rowtype;
begin
  select * into v_opp from crm.opportunities where id=p_opportunity_id;
  if not found then raise exception 'NOT_FOUND'; end if;
  select * into v_stage from crm.pipeline_stages where id=p_stage_id and pipeline_version_id=v_opp.pipeline_version_id;
  if not found then raise exception 'CRM_STAGE_SCOPE_INVALID'; end if;

  if v_stage.requires_product
     and v_opp.primary_product_id is null
     and not exists(
       select 1 from crm.opportunity_interests oi
       where oi.opportunity_id=v_opp.id and oi.interest_type='SELECTED' and oi.active
     ) then
    raise exception 'CRM_STAGE_PRODUCT_REQUIRED';
  end if;

  if v_stage.requires_next_action
     and not exists(
       select 1 from crm.opportunity_sla_state s
       where s.opportunity_id=v_opp.id and s.next_action_task_id is not null and s.next_action_due_at is not null
     ) then
    raise exception 'CRM_NEXT_ACTION_REQUIRED';
  end if;

  if v_stage.requires_loss_reason then
    if nullif(btrim(p_reason_code),'') is null then raise exception 'CRM_STAGE_LOSS_REASON_REQUIRED'; end if;
    select * into v_reason
    from crm.loss_reasons lr
    where lr.business_unit_id=v_opp.business_unit_id and lr.code=p_reason_code and lr.active
    limit 1;
    if not found then raise exception 'CRM_STAGE_LOSS_REASON_INVALID'; end if;
    if v_reason.requires_explanation and nullif(btrim(p_reason_text),'') is null then
      raise exception 'CRM_LOSS_REASON_EXPLANATION_REQUIRED';
    end if;
  end if;

  if v_stage.requires_sales_link
     and not exists(select 1 from sales.quotations q where q.opportunity_id=v_opp.id)
     and not exists(select 1 from sales.sales_orders so where so.crm_opportunity_id=v_opp.id) then
    raise exception 'CRM_STAGE_SALES_LINK_REQUIRED';
  end if;
end;
$$;

create or replace function api.crm_advance_opportunity_stage(
  p_opportunity_id uuid,
  p_to_stage_id uuid,
  p_reason_code text default null,
  p_reason_text text default null,
  p_correlation_id uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := iam.current_actor_user_id();
  v_opp crm.opportunities%rowtype;
  v_stage crm.pipeline_stages%rowtype;
  v_transition crm.stage_transitions%rowtype;
  v_history_id uuid;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_opp from crm.opportunities where id=p_opportunity_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  if v_opp.closed_at is not null then raise exception 'INVALID_STATE_TRANSITION'; end if;
  if not iam.has_permission('CRM.OPPORTUNITY.STAGE',null,v_opp.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;

  select * into v_stage from crm.pipeline_stages where id=p_to_stage_id and pipeline_version_id=v_opp.pipeline_version_id;
  if not found then raise exception 'CRM_STAGE_SCOPE_INVALID'; end if;
  if p_to_stage_id=v_opp.current_stage_id then return v_opp.current_stage_id; end if;

  select * into v_transition
  from crm.stage_transitions
  where pipeline_version_id=v_opp.pipeline_version_id
    and from_stage_id=v_opp.current_stage_id
    and to_stage_id=p_to_stage_id
    and active
  limit 1;
  if not found then raise exception 'INVALID_STATE_TRANSITION'; end if;
  if v_transition.required_permission_code is not null
     and not iam.has_permission(v_transition.required_permission_code,null,v_opp.business_unit_id,null) then
    raise exception 'PERMISSION_DENIED';
  end if;

  perform crm.assert_opportunity_stage_requirements(v_opp.id,p_to_stage_id,p_reason_code,p_reason_text);

  update crm.opportunities
     set current_stage_id=p_to_stage_id,
         closed_at=case when v_stage.stage_kind in ('WON','LOST') then now() else closed_at end,
         outcome_code=case when v_stage.stage_kind in ('WON','LOST') then v_stage.stage_kind else outcome_code end,
         updated_at=now()
   where id=v_opp.id;

  v_history_id := extensions.gen_random_uuid();
  insert into crm.opportunity_stage_history(
    id,opportunity_id,from_stage_id,to_stage_id,pipeline_version_id,actor_user_id,source_type,reason_code,reason_text,occurred_at,correlation_id
  ) values(
    v_history_id,v_opp.id,v_opp.current_stage_id,p_to_stage_id,v_opp.pipeline_version_id,v_actor,'COMMAND',p_reason_code,p_reason_text,now(),coalesce(p_correlation_id,iam.current_correlation_id())
  );
  return v_history_id;
end;
$$;

-- -----------------------------------------------------------------------------
-- Sales-owned bot quotation worker. The bot execution is the idempotency source.
-- -----------------------------------------------------------------------------
create or replace function sales.worker_create_quotation_from_bot_action(
  p_action_execution_id uuid,
  p_business_unit_id uuid,
  p_party_id uuid,
  p_seller_profile_id uuid,
  p_quotation_number text,
  p_opportunity_id uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_inserted integer;
  v_quote uuid;
  v_owner text;
  v_command text;
  v_risk text;
  v_party_ok boolean;
  v_seller_ok boolean;
begin
  if p_action_execution_id is null then raise exception 'BOT_ACTION_EXECUTION_REQUIRED'; end if;
  select d.owner_domain,d.command_name,d.risk_level
    into v_owner,v_command,v_risk
  from communications.bot_action_executions e
  join communications.bot_action_definitions d on d.id=e.action_definition_id
  where e.id=p_action_execution_id;
  if not found then raise exception 'BOT_ACTION_EXECUTION_NOT_FOUND'; end if;
  if v_owner<>'SALES' or v_command<>'CREATE_QUOTATION' or v_risk='SENSITIVE_FORBIDDEN_FOR_BOT' then
    raise exception 'BOT_ACTION_NOT_ALLOWED';
  end if;

  insert into events.inbox(consumer_name,event_id,status,received_at,attempts,metadata)
  values('sales.bot.create-quotation',p_action_execution_id,'PROCESSING',now(),1,
         jsonb_build_object('quotation_number',p_quotation_number,'opportunity_id',p_opportunity_id))
  on conflict (consumer_name,event_id) do nothing;
  get diagnostics v_inserted=row_count;

  if v_inserted=0 then
    select nullif(i.metadata->>'quotation_id','')::uuid into v_quote
    from events.inbox i where i.consumer_name='sales.bot.create-quotation' and i.event_id=p_action_execution_id;
    if v_quote is null then raise exception 'BOT_QUOTATION_EVENT_ALREADY_PROCESSING_OR_FAILED'; end if;
    return v_quote;
  end if;

  select exists(select 1 from customer.parties p where p.id=p_party_id and p.status='ACTIVE') into v_party_ok;
  select exists(select 1 from commercial.seller_profiles s where s.id=p_seller_profile_id and s.business_unit_id=p_business_unit_id and s.status='ACTIVE' and s.ended_at is null) into v_seller_ok;
  if not v_party_ok then raise exception 'QUOTE_PARTY_INVALID'; end if;
  if not v_seller_ok then raise exception 'QUOTE_SELLER_INVALID'; end if;
  perform sales.assert_crm_opportunity_scope(p_opportunity_id,p_party_id,p_business_unit_id);

  insert into sales.quotations(
    business_unit_id,party_id,seller_profile_id,quotation_number,status,opportunity_id
  ) values(
    p_business_unit_id,p_party_id,p_seller_profile_id,p_quotation_number,'ACTIVE',p_opportunity_id
  )
  on conflict (business_unit_id,quotation_number) do nothing
  returning id into v_quote;

  if v_quote is null then
    select q.id into v_quote from sales.quotations q
    where q.business_unit_id=p_business_unit_id and q.quotation_number=p_quotation_number
      and q.party_id=p_party_id and q.opportunity_id is not distinct from p_opportunity_id;
    if v_quote is null then raise exception 'BOT_QUOTATION_IDEMPOTENCY_CONFLICT'; end if;
  end if;

  update communications.bot_action_executions
     set status='SUCCEEDED',response_json=jsonb_build_object('quotation_id',v_quote),completed_at=now()
   where id=p_action_execution_id and status='STARTED';

  insert into events.outbox(
    event_type,schema_version,aggregate_domain,aggregate_type,aggregate_id,business_unit_id,
    idempotency_key,payload,status,attempts,next_attempt_at,occurred_at
  ) values(
    'sales.quotation.created',1,'SALES','QUOTATION',v_quote,p_business_unit_id,
    'sales:bot-quotation:' || p_action_execution_id::text,
    jsonb_build_object('quotation_id',v_quote,'opportunity_id',p_opportunity_id,'party_id',p_party_id,'source_action_execution_id',p_action_execution_id),
    'PENDING',0,now(),now()
  ) on conflict do nothing;

  update events.inbox
     set status='PROCESSED',processed_at=now(),last_error=null,
         metadata=coalesce(metadata,'{}'::jsonb) || jsonb_build_object('quotation_id',v_quote)
   where consumer_name='sales.bot.create-quotation' and event_id=p_action_execution_id;
  return v_quote;
exception when others then
  update events.inbox
     set status='FAILED',last_error=left(sqlerrm,4000),attempts=greatest(attempts,1)
   where consumer_name='sales.bot.create-quotation' and event_id=p_action_execution_id;
  raise;
end;
$$;

-- -----------------------------------------------------------------------------
-- Customer owns commercial customer_profile activation. CRM consumes the resulting
-- projection event separately; no cross-domain master ownership is moved to CRM.
-- -----------------------------------------------------------------------------
create or replace function customer.worker_activate_profile_from_sales_quotation(
  p_event_id uuid,
  p_quotation_id uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_inserted integer;
  v_quote sales.quotations%rowtype;
  v_profile uuid;
begin
  if p_event_id is null or p_quotation_id is null then raise exception 'CUSTOMER_PROFILE_EVENT_AND_QUOTATION_REQUIRED'; end if;

  insert into events.inbox(consumer_name,event_id,status,received_at,attempts,metadata)
  values('customer.sales-quotation-issued',p_event_id,'PROCESSING',now(),1,jsonb_build_object('quotation_id',p_quotation_id))
  on conflict (consumer_name,event_id) do nothing;
  get diagnostics v_inserted=row_count;
  if v_inserted=0 then
    select nullif(i.metadata->>'customer_profile_id','')::uuid into v_profile
    from events.inbox i where i.consumer_name='customer.sales-quotation-issued' and i.event_id=p_event_id;
    if v_profile is null then raise exception 'CUSTOMER_PROFILE_EVENT_ALREADY_PROCESSING_OR_FAILED'; end if;
    return v_profile;
  end if;

  select * into v_quote from sales.quotations where id=p_quotation_id;
  if not found then raise exception 'QUOTATION_NOT_FOUND'; end if;

  insert into customer.customer_profiles(party_id,business_unit_id,status,customer_since)
  values(v_quote.party_id,v_quote.business_unit_id,'ACTIVE',now())
  on conflict (party_id,business_unit_id) do update
    set status='ACTIVE',customer_since=coalesce(customer.customer_profiles.customer_since,excluded.customer_since),updated_at=now()
  returning id into v_profile;

  insert into events.outbox(
    event_type,schema_version,aggregate_domain,aggregate_type,aggregate_id,business_unit_id,
    idempotency_key,payload,status,attempts,next_attempt_at,occurred_at
  ) values(
    'customer.profile.activated',1,'CUSTOMER','CUSTOMER_PROFILE',v_profile,v_quote.business_unit_id,
    'customer:profile:quotation:' || p_quotation_id::text,
    jsonb_build_object('customer_profile_id',v_profile,'party_id',v_quote.party_id,'business_unit_id',v_quote.business_unit_id,'quotation_id',p_quotation_id,'opportunity_id',v_quote.opportunity_id),
    'PENDING',0,now(),now()
  ) on conflict do nothing;

  update events.inbox
     set status='PROCESSED',processed_at=now(),last_error=null,
         metadata=coalesce(metadata,'{}'::jsonb) || jsonb_build_object('customer_profile_id',v_profile)
   where consumer_name='customer.sales-quotation-issued' and event_id=p_event_id;
  return v_profile;
exception when others then
  update events.inbox
     set status='FAILED',last_error=left(sqlerrm,4000),attempts=greatest(attempts,1)
   where consumer_name='customer.sales-quotation-issued' and event_id=p_event_id;
  raise;
end;
$$;

create or replace function crm.worker_apply_customer_profile_activated(
  p_event_id uuid,
  p_party_id uuid,
  p_business_unit_id uuid,
  p_customer_profile_id uuid
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_inserted integer;
begin
  insert into events.inbox(consumer_name,event_id,status,received_at,attempts,metadata)
  values('crm.customer-profile-activated',p_event_id,'PROCESSING',now(),1,
         jsonb_build_object('party_id',p_party_id,'business_unit_id',p_business_unit_id,'customer_profile_id',p_customer_profile_id))
  on conflict (consumer_name,event_id) do nothing;
  get diagnostics v_inserted=row_count;
  if v_inserted=0 then return false; end if;

  if not exists(select 1 from customer.customer_profiles cp where cp.id=p_customer_profile_id and cp.party_id=p_party_id and cp.business_unit_id=p_business_unit_id and cp.status='ACTIVE') then
    raise exception 'CUSTOMER_PROFILE_SCOPE_INVALID';
  end if;

  update crm.prospect_profiles
     set customer_profile_id=p_customer_profile_id,
         customer_profile_activated_at=coalesce(customer_profile_activated_at,now()),
         updated_at=now()
   where party_id=p_party_id and business_unit_id=p_business_unit_id;

  update events.inbox set status='PROCESSED',processed_at=now(),last_error=null
   where consumer_name='crm.customer-profile-activated' and event_id=p_event_id;
  return true;
exception when others then
  update events.inbox
     set status='FAILED',last_error=left(sqlerrm,4000),attempts=greatest(attempts,1)
   where consumer_name='crm.customer-profile-activated' and event_id=p_event_id;
  raise;
end;
$$;

-- Internal helper is not a browser/worker API.
revoke all on function crm.assert_opportunity_stage_requirements(uuid,uuid,text,text) from public,anon,authenticated,app_api,app_worker;

-- New worker interfaces: server-only.
revoke all on function communications.worker_process_inbound_message(uuid,text,text,text,text,text,timestamptz,text) from public,anon,authenticated,app_api;
revoke all on function communications.worker_enqueue_outbound_message(uuid,uuid,text,text,jsonb) from public,anon,authenticated,app_api;
revoke all on function crm.worker_assignment_exclusion_codes(boolean,boolean,boolean,boolean,numeric,numeric) from public,anon,authenticated,app_api;
revoke all on function sales.worker_create_quotation_from_bot_action(uuid,uuid,uuid,uuid,text,uuid) from public,anon,authenticated,app_api;
revoke all on function customer.worker_activate_profile_from_sales_quotation(uuid,uuid) from public,anon,authenticated,app_api;
revoke all on function crm.worker_apply_customer_profile_activated(uuid,uuid,uuid,uuid) from public,anon,authenticated,app_api;

grant execute on function communications.worker_process_inbound_message(uuid,text,text,text,text,text,timestamptz,text) to app_worker;
grant execute on function communications.worker_enqueue_outbound_message(uuid,uuid,text,text,jsonb) to app_worker;
grant execute on function crm.worker_assignment_exclusion_codes(boolean,boolean,boolean,boolean,numeric,numeric) to app_worker;
grant execute on function sales.worker_create_quotation_from_bot_action(uuid,uuid,uuid,uuid,text,uuid) to app_worker;
grant execute on function customer.worker_activate_profile_from_sales_quotation(uuid,uuid) to app_worker;
grant execute on function crm.worker_apply_customer_profile_activated(uuid,uuid,uuid,uuid) to app_worker;
