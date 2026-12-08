-- ST-9-15 — Workers / Integrations / Observability / Full Acceptance
-- Reuses Foundation events.outbox/inbox/dead_letters. No provider secrets/configuration.

create or replace function communications.worker_claim_webhook_events(
  p_worker text,
  p_limit integer default 20
)
returns table (
  event_id uuid,
  channel_account_id uuid,
  provider_code text,
  external_event_id text,
  event_type text,
  payload jsonb,
  request_id uuid,
  attempts integer
)
language plpgsql
security definer
set search_path = ''
as $$
begin
  if nullif(btrim(p_worker),'') is null then
    raise exception 'WORKER_NAME_REQUIRED';
  end if;
  if p_limit < 1 or p_limit > 100 then
    raise exception 'WORKER_LIMIT_OUT_OF_RANGE';
  end if;

  return query
  with claimed as (
    select w.id
    from communications.webhook_events w
    where w.signature_verified = true
      and w.status in ('RECEIVED','FAILED')
      and w.attempts < 5
    order by w.received_at, w.id
    for update skip locked
    limit p_limit
  ), updated as (
    update communications.webhook_events w
       set status = 'PROCESSING',
           attempts = w.attempts + 1,
           last_error = null
      from claimed c
     where w.id = c.id
    returning w.id, w.channel_account_id, w.provider_code::text,
              w.external_event_id::text, w.event_type::text, w.payload,
              w.request_id, w.attempts
  )
  select u.id, u.channel_account_id, u.provider_code, u.external_event_id,
         u.event_type, u.payload, u.request_id, u.attempts
  from updated u;
end;
$$;

create or replace function communications.worker_mark_webhook_processed(p_event_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  update communications.webhook_events
     set status = 'PROCESSED', processed_at = now(), last_error = null
   where id = p_event_id and status = 'PROCESSING';
  if not found then
    raise exception 'WEBHOOK_EVENT_NOT_PROCESSING';
  end if;
end;
$$;

create or replace function communications.worker_mark_webhook_failed(
  p_event_id uuid,
  p_error text,
  p_max_attempts integer default 5
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_event communications.webhook_events%rowtype;
  v_terminal boolean;
begin
  if nullif(btrim(p_error),'') is null then
    raise exception 'WEBHOOK_ERROR_REQUIRED';
  end if;
  if p_max_attempts < 1 or p_max_attempts > 20 then
    raise exception 'WEBHOOK_MAX_ATTEMPTS_OUT_OF_RANGE';
  end if;

  select * into v_event
  from communications.webhook_events
  where id = p_event_id
  for update;

  if not found or v_event.status <> 'PROCESSING' then
    raise exception 'WEBHOOK_EVENT_NOT_PROCESSING';
  end if;

  v_terminal := v_event.attempts >= p_max_attempts;

  update communications.webhook_events
     set status = 'FAILED',
         last_error = left(p_error, 4000),
         processed_at = case when v_terminal then now() else null end
   where id = p_event_id;

  if v_terminal and not exists (
    select 1 from events.dead_letters d
    where d.source_type = 'WEBHOOK'
      and d.event_id = p_event_id
      and d.status = 'OPEN'
  ) then
    insert into events.dead_letters(
      source_type,event_id,consumer_name,error_code,error_message,payload,
      attempts,status,first_failed_at,last_failed_at
    ) values (
      'WEBHOOK',p_event_id,'communications.webhook-worker','WEBHOOK_RETRY_EXHAUSTED',
      left(p_error,4000),v_event.payload,v_event.attempts,'OPEN',now(),now()
    );
  end if;

  return v_terminal;
end;
$$;

create or replace function crm.worker_request_sla_task(
  p_event_id uuid,
  p_opportunity_id uuid,
  p_breach_code text,
  p_due_at timestamptz,
  p_payload jsonb default '{}'::jsonb
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_bu uuid;
  v_inserted integer;
begin
  if p_event_id is null or p_opportunity_id is null then
    raise exception 'SLA_WORKER_EVENT_AND_OPPORTUNITY_REQUIRED';
  end if;
  if nullif(btrim(p_breach_code),'') is null or p_due_at is null then
    raise exception 'SLA_WORKER_BREACH_AND_DUE_REQUIRED';
  end if;

  select o.business_unit_id into v_bu
  from crm.opportunities o
  where o.id = p_opportunity_id;
  if v_bu is null then
    raise exception 'SLA_WORKER_OPPORTUNITY_NOT_FOUND';
  end if;

  insert into events.inbox(consumer_name,event_id,status,received_at,attempts,metadata)
  values ('crm.sla.task-request',p_event_id,'PROCESSING',now(),1,
          jsonb_build_object('opportunity_id',p_opportunity_id,'breach_code',p_breach_code))
  on conflict (consumer_name,event_id) do nothing;
  get diagnostics v_inserted = row_count;

  if v_inserted = 0 then
    return false;
  end if;

  insert into events.outbox(
    event_type,schema_version,aggregate_domain,aggregate_type,aggregate_id,
    business_unit_id,idempotency_key,payload,status,attempts,next_attempt_at,occurred_at
  ) values (
    'task.create_requested',1,'CRM','OPPORTUNITY',p_opportunity_id,
    v_bu,'crm-sla-task:' || p_event_id::text,
    jsonb_build_object(
      'source','CRM_SLA',
      'source_event_id',p_event_id,
      'opportunity_id',p_opportunity_id,
      'breach_code',p_breach_code,
      'due_at',p_due_at,
      'payload',coalesce(p_payload,'{}'::jsonb)
    ),'PENDING',0,now(),now()
  );

  update events.inbox
     set status='PROCESSED', processed_at=now(), last_error=null
   where consumer_name='crm.sla.task-request' and event_id=p_event_id;

  return true;
exception when others then
  update events.inbox
     set status='FAILED', last_error=left(sqlerrm,4000), attempts=greatest(attempts,1)
   where consumer_name='crm.sla.task-request' and event_id=p_event_id;
  raise;
end;
$$;

create or replace function communications.worker_health()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'received', count(*) filter (where w.status='RECEIVED'),
    'processing', count(*) filter (where w.status='PROCESSING'),
    'failed', count(*) filter (where w.status='FAILED'),
    'processed', count(*) filter (where w.status='PROCESSED'),
    'oldest_pending_at', min(w.received_at) filter (where w.status in ('RECEIVED','FAILED')),
    'open_dead_letters', (select count(*) from events.dead_letters d where d.source_type='WEBHOOK' and d.status='OPEN')
  )
  from communications.webhook_events w;
$$;

create or replace function crm.worker_health()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'sla_inbox_processing', (select count(*) from events.inbox i where i.consumer_name='crm.sla.task-request' and i.status='PROCESSING'),
    'sla_inbox_failed', (select count(*) from events.inbox i where i.consumer_name='crm.sla.task-request' and i.status in ('FAILED','DEAD')),
    'task_requests_pending', (select count(*) from events.outbox o where o.event_type='task.create_requested' and o.aggregate_domain='CRM' and o.status in ('PENDING','FAILED')),
    'task_requests_dead', (select count(*) from events.outbox o where o.event_type='task.create_requested' and o.aggregate_domain='CRM' and o.status='DEAD')
  );
$$;

revoke all on function communications.worker_claim_webhook_events(text,integer) from public, anon, authenticated, app_api;
revoke all on function communications.worker_mark_webhook_processed(uuid) from public, anon, authenticated, app_api;
revoke all on function communications.worker_mark_webhook_failed(uuid,text,integer) from public, anon, authenticated, app_api;
revoke all on function crm.worker_request_sla_task(uuid,uuid,text,timestamptz,jsonb) from public, anon, authenticated, app_api;
revoke all on function communications.worker_health() from public, anon, authenticated, app_api;
revoke all on function crm.worker_health() from public, anon, authenticated, app_api;

grant execute on function communications.worker_claim_webhook_events(text,integer) to app_worker;
grant execute on function communications.worker_mark_webhook_processed(uuid) to app_worker;
grant execute on function communications.worker_mark_webhook_failed(uuid,text,integer) to app_worker;
grant execute on function crm.worker_request_sla_task(uuid,uuid,text,timestamptz,jsonb) to app_worker;
grant execute on function communications.worker_health() to app_worker;
grant execute on function crm.worker_health() to app_worker;
