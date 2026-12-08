-- CYPMBX FASE 9 / ST-9-12 — API Commands / Curated Views
-- Canonical sources: 14_FASE_2H + 14A + 14B.
-- Scope: curated access surfaces only. No new SoR tables, IAM seeds, final browser grants, RLS policies or Realtime configuration.

-- -----------------------------------------------------------------------------
-- Curated read surfaces. They are SECURITY INVOKER by design and remain browser-
-- inaccessible until ST-9-14 grants/policies are completed.
-- -----------------------------------------------------------------------------
create or replace view api.crm_opportunity_worklist_v
with (security_invoker = true)
as
select
  o.id as opportunity_id,
  o.opportunity_no,
  o.party_id,
  o.business_unit_id,
  o.pipeline_version_id,
  o.current_stage_id,
  ps.code as stage_code,
  ps.name as stage_name,
  ps.stage_kind,
  o.current_assignment_id,
  o.assigned_seller_id,
  sp.user_id as assigned_user_id,
  o.priority_code,
  o.purchase_intent_code,
  o.purchase_intent_date,
  o.budget_amount,
  o.currency_code,
  o.primary_product_id,
  o.latest_activity_at,
  o.closed_at,
  o.outcome_code,
  o.created_at,
  o.updated_at
from crm.opportunities o
join crm.pipeline_stages ps on ps.id=o.current_stage_id
left join commercial.seller_profiles sp on sp.id=o.assigned_seller_id;

create or replace view api.communication_inbox_v
with (security_invoker = true)
as
select
  c.id as conversation_id,
  c.channel_account_id,
  c.customer_party_id,
  c.business_unit_id,
  c.status,
  c.subject,
  c.current_owner_user_id,
  c.current_owner_membership_id,
  c.current_queue_code,
  c.opened_at,
  c.last_message_at,
  c.closed_at,
  c.version_no,
  lm.id as latest_message_id,
  lm.direction as latest_message_direction,
  lm.message_type as latest_message_type,
  lm.body_text as latest_message_body,
  lm.accepted_at as latest_message_accepted_at
from communications.conversations c
left join lateral (
  select m.id,m.direction,m.message_type,m.body_text,m.accepted_at
  from communications.messages m
  where m.conversation_id=c.id
  order by m.accepted_at desc,m.id desc
  limit 1
) lm on true;

create or replace view api.bot_session_status_v
with (security_invoker = true)
as
select
  s.id as bot_session_id,
  s.conversation_id,
  c.business_unit_id,
  s.flow_id,
  s.flow_version_id,
  s.current_node_id,
  n.node_key as current_node_key,
  n.node_type as current_node_type,
  s.status,
  s.started_at,
  s.last_event_at,
  s.ended_at,
  s.entry_trigger,
  s.correlation_id,
  h.id as active_handoff_id,
  h.status as active_handoff_status,
  h.target_type as active_handoff_target_type,
  h.target_user_id as active_handoff_target_user_id,
  h.target_queue_code as active_handoff_target_queue_code,
  h.target_domain as active_handoff_target_domain
from communications.bot_sessions s
join communications.conversations c on c.id=s.conversation_id
left join communications.bot_flow_nodes n on n.id=s.current_node_id
left join lateral (
  select bh.*
  from communications.bot_handoffs bh
  where bh.bot_session_id=s.id and bh.status='REQUESTED'
  order by bh.requested_at desc
  limit 1
) h on true;

create or replace view api.message_template_catalog_v
with (security_invoker = true)
as
select
  t.id as template_id,
  t.business_unit_id,
  t.channel_id,
  t.code,
  t.purpose_domain,
  t.name,
  t.active,
  v.id as template_version_id,
  v.version_no,
  v.status as version_status,
  v.language_code,
  v.body_template,
  v.provider_template_name,
  v.variables_schema_json,
  v.published_at
from communications.message_templates t
left join lateral (
  select tv.*
  from communications.message_template_versions tv
  where tv.template_id=t.id and tv.status in ('ACTIVE','PUBLISHED')
  order by tv.version_no desc
  limit 1
) v on true;

revoke all on api.crm_opportunity_worklist_v from public, anon, authenticated;
revoke all on api.communication_inbox_v from public, anon, authenticated;
revoke all on api.bot_session_status_v from public, anon, authenticated;
revoke all on api.message_template_catalog_v from public, anon, authenticated;
grant select on api.crm_opportunity_worklist_v, api.communication_inbox_v, api.bot_session_status_v, api.message_template_catalog_v to app_api;

comment on view api.crm_opportunity_worklist_v is 'ST-9-12 curated CRM opportunity worklist. Browser grants remain deferred to ST-9-14.';
comment on view api.communication_inbox_v is 'ST-9-12 curated Communications inbox. Browser grants remain deferred to ST-9-14.';
comment on view api.bot_session_status_v is 'ST-9-12 curated bot runtime status. Browser grants remain deferred to ST-9-14.';
comment on view api.message_template_catalog_v is 'ST-9-12 curated published/active template catalog. Browser grants remain deferred to ST-9-14.';

-- -----------------------------------------------------------------------------
-- CRM commands.
-- Permission codes referenced here are intentionally not seeded by ST-9-12.
-- ST-9-13 owns IAM permission/technical seeds.
-- -----------------------------------------------------------------------------
create or replace function api.crm_assign_opportunity(
  p_opportunity_id uuid,
  p_seller_profile_id uuid,
  p_reason_code text default null,
  p_reason_text text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := iam.current_actor_user_id();
  v_opp crm.opportunities%rowtype;
  v_seller commercial.seller_profiles%rowtype;
  v_assignment_id uuid;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;

  select * into v_opp from crm.opportunities where id=p_opportunity_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  if v_opp.closed_at is not null then raise exception 'INVALID_STATE_TRANSITION'; end if;
  if not iam.has_permission('CRM.OPPORTUNITY.ASSIGN',null,v_opp.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;

  select * into v_seller from commercial.seller_profiles where id=p_seller_profile_id;
  if not found or v_seller.status<>'ACTIVE' or v_seller.business_unit_id<>v_opp.business_unit_id then
    raise exception 'CRM_SELLER_SCOPE_INVALID';
  end if;

  if v_opp.assigned_seller_id=p_seller_profile_id and v_opp.current_assignment_id is not null then
    return v_opp.current_assignment_id;
  end if;

  update crm.opportunity_assignments
     set ended_at=now(), ended_by_user_id=v_actor
   where opportunity_id=v_opp.id and ended_at is null;

  v_assignment_id := gen_random_uuid();
  insert into crm.opportunity_assignments(
    id,opportunity_id,seller_profile_id,assigned_by_user_id,assignment_type,reason_code,reason_text,started_at
  ) values (
    v_assignment_id,v_opp.id,p_seller_profile_id,v_actor,'MANUAL',p_reason_code,p_reason_text,now()
  );

  update crm.opportunities
     set current_assignment_id=v_assignment_id, assigned_seller_id=p_seller_profile_id, updated_at=now()
   where id=v_opp.id;

  return v_assignment_id;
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

  if v_stage.requires_product and v_opp.primary_product_id is null then raise exception 'CRM_STAGE_PRODUCT_REQUIRED'; end if;
  if v_stage.requires_loss_reason and nullif(btrim(p_reason_code),'') is null then raise exception 'CRM_STAGE_LOSS_REASON_REQUIRED'; end if;
  if v_stage.requires_sales_link
     and not exists(select 1 from sales.quotations q where q.opportunity_id=v_opp.id)
     and not exists(select 1 from sales.sales_orders so where so.crm_opportunity_id=v_opp.id) then
    raise exception 'CRM_STAGE_SALES_LINK_REQUIRED';
  end if;

  update crm.opportunities
     set current_stage_id=p_to_stage_id,
         closed_at=case when v_stage.stage_kind in ('WON','LOST') then now() else closed_at end,
         outcome_code=case when v_stage.stage_kind in ('WON','LOST') then v_stage.stage_kind else outcome_code end,
         updated_at=now()
   where id=v_opp.id;

  v_history_id := gen_random_uuid();
  insert into crm.opportunity_stage_history(
    id,opportunity_id,from_stage_id,to_stage_id,pipeline_version_id,actor_user_id,source_type,reason_code,reason_text,occurred_at,correlation_id
  ) values (
    v_history_id,v_opp.id,v_opp.current_stage_id,p_to_stage_id,v_opp.pipeline_version_id,v_actor,'COMMAND',p_reason_code,p_reason_text,now(),coalesce(p_correlation_id,iam.current_correlation_id())
  );
  return v_history_id;
end;
$$;

-- -----------------------------------------------------------------------------
-- Communications command wrapper. Domain command owns the write and its existing
-- permission/idempotency rules.
-- -----------------------------------------------------------------------------
create or replace function api.communication_send_message(
  p_conversation_id uuid,
  p_message_type text,
  p_body_text text default null,
  p_document_file_id uuid default null,
  p_reply_to_message_id uuid default null,
  p_metadata jsonb default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
begin
  if iam.current_actor_user_id() is null then raise exception 'AUTH_REQUIRED'; end if;
  return communications.append_message(
    p_conversation_id,'OUTBOUND',p_message_type,p_body_text,p_document_file_id,
    null,null,iam.current_actor_user_id(),p_reply_to_message_id,null,null,p_metadata
  );
end;
$$;

-- -----------------------------------------------------------------------------
-- Bot runtime commands. The permission code is intentionally referenced but not
-- seeded until ST-9-13.
-- -----------------------------------------------------------------------------
create or replace function api.bot_start_session(
  p_conversation_id uuid,
  p_entry_trigger text,
  p_correlation_id uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := iam.current_actor_user_id();
  v_conversation communications.conversations%rowtype;
  v_publication communications.bot_flow_publications%rowtype;
  v_entry_node uuid;
  v_existing uuid;
  v_session_id uuid;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_conversation from communications.conversations where id=p_conversation_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  if not iam.has_permission('COMMUNICATION.BOT_OPERATE',null,v_conversation.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;

  select p.* into v_publication
  from communications.bot_flow_publications p
  where p.business_unit_id=v_conversation.business_unit_id
    and p.status='PUBLISHED'
    and (p.channel_account_id=v_conversation.channel_account_id or p.channel_account_id is null)
  order by (p.channel_account_id is not null) desc,p.published_at desc
  limit 1;
  if not found then raise exception 'BOT_FLOW_PUBLICATION_NOT_FOUND'; end if;

  select v.entry_node_id into v_entry_node from communications.bot_flow_versions v where v.id=v_publication.flow_version_id and v.status='PUBLISHED';
  if v_entry_node is null then raise exception 'BOT_FLOW_ENTRY_NODE_NOT_FOUND'; end if;

  select s.id into v_existing
  from communications.bot_sessions s
  where s.conversation_id=p_conversation_id
    and s.flow_version_id=v_publication.flow_version_id
    and s.entry_trigger is not distinct from p_entry_trigger
  order by s.started_at desc limit 1;
  if v_existing is not null then return v_existing; end if;

  if exists(select 1 from communications.bot_sessions s where s.conversation_id=p_conversation_id and s.status in ('ACTIVE_BOT','WAITING','PAUSED_HUMAN')) then
    raise exception 'BOT_SESSION_ALREADY_ACTIVE';
  end if;

  v_session_id := gen_random_uuid();
  insert into communications.bot_sessions(
    id,conversation_id,flow_id,flow_version_id,current_node_id,status,started_at,last_event_at,entry_trigger,correlation_id
  ) values (
    v_session_id,p_conversation_id,v_publication.flow_id,v_publication.flow_version_id,v_entry_node,'ACTIVE_BOT',now(),now(),p_entry_trigger,p_correlation_id
  );
  insert into communications.bot_session_events(
    id,bot_session_id,node_id,sequence_no,event_type,input_json,output_json,occurred_at,correlation_id
  ) values (
    gen_random_uuid(),v_session_id,v_entry_node,1,'session_started',jsonb_build_object('entry_trigger',p_entry_trigger),null,now(),p_correlation_id
  );
  return v_session_id;
end;
$$;

create or replace function api.bot_advance_session(
  p_bot_session_id uuid,
  p_expected_node_id uuid,
  p_to_node_id uuid,
  p_event_type text default 'node_completed',
  p_input_json jsonb default null,
  p_output_json jsonb default null,
  p_correlation_id uuid default null
)
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := iam.current_actor_user_id();
  v_session communications.bot_sessions%rowtype;
  v_bu uuid;
  v_node communications.bot_flow_nodes%rowtype;
  v_seq bigint;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_session from communications.bot_sessions where id=p_bot_session_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  select business_unit_id into v_bu from communications.conversations where id=v_session.conversation_id;
  if v_bu is null then raise exception 'NOT_FOUND'; end if;
  if not iam.has_permission('COMMUNICATION.BOT_OPERATE',null,v_bu,null) then raise exception 'PERMISSION_DENIED'; end if;
  if v_session.status not in ('ACTIVE_BOT','WAITING') then raise exception 'INVALID_STATE_TRANSITION'; end if;
  if v_session.current_node_id is distinct from p_expected_node_id then raise exception 'CONCURRENCY_CONFLICT'; end if;

  select * into v_node from communications.bot_flow_nodes
  where id=p_to_node_id and flow_version_id=v_session.flow_version_id and active;
  if not found then raise exception 'BOT_SESSION_NODE_VERSION_MISMATCH'; end if;

  select coalesce(max(sequence_no),0)+1 into v_seq from communications.bot_session_events where bot_session_id=p_bot_session_id;
  insert into communications.bot_session_events(
    id,bot_session_id,node_id,sequence_no,event_type,input_json,output_json,occurred_at,correlation_id
  ) values (
    gen_random_uuid(),p_bot_session_id,p_expected_node_id,v_seq,p_event_type,p_input_json,p_output_json,now(),coalesce(p_correlation_id,iam.current_correlation_id())
  );

  update communications.bot_sessions
     set current_node_id=p_to_node_id,
         status=case when v_node.node_type='END' then 'COMPLETED' else 'ACTIVE_BOT' end,
         ended_at=case when v_node.node_type='END' then now() else null end,
         last_event_at=now()
   where id=p_bot_session_id;
  return v_seq;
end;
$$;

create or replace function api.bot_request_handoff(
  p_bot_session_id uuid,
  p_target_type text,
  p_target_user_id uuid default null,
  p_target_queue_code text default null,
  p_target_domain text default null,
  p_reason_code text default 'HUMAN_REQUESTED',
  p_reason_text text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := iam.current_actor_user_id();
  v_session communications.bot_sessions%rowtype;
  v_bu uuid;
  v_existing uuid;
  v_id uuid;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_session from communications.bot_sessions where id=p_bot_session_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  select business_unit_id into v_bu from communications.conversations where id=v_session.conversation_id;
  if v_bu is null then raise exception 'NOT_FOUND'; end if;
  if not iam.has_permission('COMMUNICATION.TRANSFER',null,v_bu,null) then raise exception 'PERMISSION_DENIED'; end if;

  select id into v_existing from communications.bot_handoffs
  where bot_session_id=p_bot_session_id and status='REQUESTED'
  order by requested_at desc limit 1;
  if v_existing is not null then return v_existing; end if;

  v_id:=gen_random_uuid();
  insert into communications.bot_handoffs(
    id,bot_session_id,conversation_id,target_type,target_user_id,target_queue_code,target_domain,reason_code,reason_text,status,requested_at
  ) values (
    v_id,p_bot_session_id,v_session.conversation_id,p_target_type,p_target_user_id,p_target_queue_code,p_target_domain,p_reason_code,p_reason_text,'REQUESTED',now()
  );
  return v_id;
end;
$$;

create or replace function api.bot_accept_handoff(p_handoff_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := iam.current_actor_user_id();
  v_handoff communications.bot_handoffs%rowtype;
  v_conversation communications.conversations%rowtype;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_handoff from communications.bot_handoffs where id=p_handoff_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  select * into v_conversation from communications.conversations where id=v_handoff.conversation_id for update;
  if not iam.has_permission('COMMUNICATION.TRANSFER',null,v_conversation.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if v_handoff.status='ACCEPTED' then return v_handoff.id; end if;
  if v_handoff.status<>'REQUESTED' then raise exception 'INVALID_STATE_TRANSITION'; end if;

  if v_handoff.target_type='USER' then
    perform communications.transfer_conversation(v_handoff.conversation_id,v_handoff.target_user_id,null,null,'BOT_HANDOFF_ACCEPTED',v_conversation.version_no);
  elsif v_handoff.target_type='QUEUE' then
    perform communications.transfer_conversation(v_handoff.conversation_id,null,null,v_handoff.target_queue_code,'BOT_HANDOFF_ACCEPTED',v_conversation.version_no);
  end if;

  update communications.bot_handoffs
     set status='ACCEPTED',accepted_at=now(),accepted_by=v_actor
   where id=v_handoff.id;
  return v_handoff.id;
end;
$$;

-- Existing ST-9-09 trigger intentionally blocked direct PAUSED_HUMAN -> ACTIVE_BOT.
-- ST-9-12 adds the authorized command path while preserving the direct-write block.
create or replace function communications.bot_session_guard_write()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op='UPDATE' then
    if new.conversation_id<>old.conversation_id
       or new.flow_id<>old.flow_id
       or new.flow_version_id<>old.flow_version_id
       or new.started_at<>old.started_at then
      raise exception 'BOT_SESSION_IDENTITY_IMMUTABLE';
    end if;
    if old.status in ('COMPLETED','ABANDONED','ERROR') then raise exception 'BOT_SESSION_TERMINAL_IMMUTABLE'; end if;
    if old.status='PAUSED_HUMAN' and new.status='ACTIVE_BOT'
       and current_setting('app.bot_resume_authorized',true) is distinct from '1' then
      raise exception 'BOT_SESSION_RESUME_REQUIRES_COMMAND';
    end if;
    if old.status='ACTIVE_BOT' and new.status not in ('ACTIVE_BOT','WAITING','PAUSED_HUMAN','COMPLETED','ABANDONED','ERROR') then
      raise exception 'BOT_SESSION_INVALID_TRANSITION';
    elsif old.status='WAITING' and new.status not in ('WAITING','ACTIVE_BOT','PAUSED_HUMAN','COMPLETED','ABANDONED','ERROR') then
      raise exception 'BOT_SESSION_INVALID_TRANSITION';
    elsif old.status='PAUSED_HUMAN' and new.status not in ('PAUSED_HUMAN','ACTIVE_BOT','COMPLETED','ABANDONED','ERROR') then
      raise exception 'BOT_SESSION_INVALID_TRANSITION';
    end if;
  end if;
  return new;
end;
$$;

create or replace function api.bot_resume_session(p_bot_session_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := iam.current_actor_user_id();
  v_session communications.bot_sessions%rowtype;
  v_bu uuid;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_session from communications.bot_sessions where id=p_bot_session_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  select business_unit_id into v_bu from communications.conversations where id=v_session.conversation_id;
  if v_bu is null then raise exception 'NOT_FOUND'; end if;
  if not iam.has_permission('COMMUNICATION.BOT_OPERATE',null,v_bu,null) then raise exception 'PERMISSION_DENIED'; end if;
  if v_session.status='ACTIVE_BOT' then return v_session.id; end if;
  if v_session.status<>'PAUSED_HUMAN' then raise exception 'INVALID_STATE_TRANSITION'; end if;
  if exists(select 1 from communications.bot_handoffs h where h.bot_session_id=v_session.id and h.status='REQUESTED') then
    raise exception 'BOT_HANDOFF_STILL_REQUESTED';
  end if;

  perform set_config('app.bot_resume_authorized','1',true);
  update communications.bot_sessions set status='ACTIVE_BOT',last_event_at=now() where id=v_session.id;
  perform set_config('app.bot_resume_authorized','0',true);
  return v_session.id;
exception when others then
  perform set_config('app.bot_resume_authorized','0',true);
  raise;
end;
$$;

-- Function privileges: no browser execution is opened in ST-9-12. Server role only.
revoke all on function api.crm_assign_opportunity(uuid,uuid,text,text) from public, anon, authenticated;
revoke all on function api.crm_advance_opportunity_stage(uuid,uuid,text,text,uuid) from public, anon, authenticated;
revoke all on function api.communication_send_message(uuid,text,text,uuid,uuid,jsonb) from public, anon, authenticated;
revoke all on function api.bot_start_session(uuid,text,uuid) from public, anon, authenticated;
revoke all on function api.bot_advance_session(uuid,uuid,uuid,text,jsonb,jsonb,uuid) from public, anon, authenticated;
revoke all on function api.bot_request_handoff(uuid,text,uuid,text,text,text,text) from public, anon, authenticated;
revoke all on function api.bot_accept_handoff(uuid) from public, anon, authenticated;
revoke all on function api.bot_resume_session(uuid) from public, anon, authenticated;

grant execute on function api.crm_assign_opportunity(uuid,uuid,text,text) to app_api;
grant execute on function api.crm_advance_opportunity_stage(uuid,uuid,text,text,uuid) to app_api;
grant execute on function api.communication_send_message(uuid,text,text,uuid,uuid,jsonb) to app_api;
grant execute on function api.bot_start_session(uuid,text,uuid) to app_api;
grant execute on function api.bot_advance_session(uuid,uuid,uuid,text,jsonb,jsonb,uuid) to app_api, app_worker;
grant execute on function api.bot_request_handoff(uuid,text,uuid,text,text,text,text) to app_api;
grant execute on function api.bot_accept_handoff(uuid) to app_api;
grant execute on function api.bot_resume_session(uuid) to app_api;

comment on function api.crm_assign_opportunity(uuid,uuid,text,text) is 'ST-9-12 curated CRM command. Requires CRM.OPPORTUNITY.ASSIGN permission seeded in ST-9-13.';
comment on function api.crm_advance_opportunity_stage(uuid,uuid,text,text,uuid) is 'ST-9-12 curated CRM stage command. Requires CRM.OPPORTUNITY.STAGE plus transition permission when configured.';
comment on function api.communication_send_message(uuid,text,text,uuid,uuid,jsonb) is 'ST-9-12 curated wrapper over communications.append_message; existing COMMUNICATION.SEND guard remains authoritative.';
comment on function api.bot_start_session(uuid,text,uuid) is 'ST-9-12 curated bot start command. Requires COMMUNICATION.BOT_OPERATE permission seeded in ST-9-13.';
comment on function api.bot_advance_session(uuid,uuid,uuid,text,jsonb,jsonb,uuid) is 'ST-9-12 curated bot advance command with optimistic current-node check and append-only event.';
comment on function api.bot_request_handoff(uuid,text,uuid,text,text,text,text) is 'ST-9-12 curated human handoff request; COMMUNICATION.TRANSFER guard applies.';
comment on function api.bot_accept_handoff(uuid) is 'ST-9-12 curated handoff acceptance and conversation transfer command.';
comment on function api.bot_resume_session(uuid) is 'ST-9-12 authorized ResumeBot path; direct PAUSED_HUMAN to ACTIVE_BOT writes remain blocked.';
