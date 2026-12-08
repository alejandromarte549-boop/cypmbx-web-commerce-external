-- ST-9-15 corrective migration — inbound worker prospect upsert ambiguity fix.
-- Preserves migration history by replacing only the affected function after 181/182.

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
  on conflict on constraint crm_prospect_profiles_party_bu_uq do update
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

revoke all on function communications.worker_process_inbound_message(uuid,text,text,text,text,text,timestamptz,text)
  from public, anon, authenticated, app_api;
grant execute on function communications.worker_process_inbound_message(uuid,text,text,text,text,text,timestamptz,text)
  to app_worker;
