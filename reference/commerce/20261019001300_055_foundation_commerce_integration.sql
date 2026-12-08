-- CYPMBX FASE 4 — Foundation contracts/integration (Tasks / Audit / Customer)
-- Additive migration. Applied migrations 001–054 remain immutable.
-- Customer/Party continues as the canonical customer SoR; this migration closes
-- the missing Tasks -> Audit contract while preserving the existing Tasks API.

create or replace function tasks.create_task(
  p_task_type_id uuid,
  p_business_unit_id uuid,
  p_source_domain text,
  p_source_entity_type text,
  p_source_entity_id uuid,
  p_title text,
  p_owner_user_id uuid default null,
  p_owner_membership_id uuid default null,
  p_queue_code text default null,
  p_legal_entity_id uuid default null,
  p_location_id uuid default null,
  p_description text default null,
  p_priority smallint default null,
  p_due_at timestamptz default null,
  p_metadata jsonb default null
)
returns uuid
language plpgsql
security definer
set search_path=''
as $$
declare
  v_actor uuid := iam.current_actor_user_id();
  v_id uuid := gen_random_uuid();
  v_default_priority smallint;
  v_default_sla int;
  v_status text;
  v_priority smallint;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('TASK.MANAGE',p_legal_entity_id,p_business_unit_id,p_location_id) then
    raise exception 'PERMISSION_DENIED';
  end if;

  select default_priority,default_sla_minutes
  into v_default_priority,v_default_sla
  from tasks.task_types
  where id=p_task_type_id and active;

  if v_default_priority is null then raise exception 'NOT_FOUND: task type'; end if;

  v_priority := coalesce(p_priority,v_default_priority);
  v_status := case
    when p_owner_user_id is not null or p_owner_membership_id is not null or p_queue_code is not null then 'ASSIGNED'
    else 'OPEN'
  end;

  insert into tasks.tasks(
    id,task_type_id,legal_entity_id,business_unit_id,location_id,
    source_domain,source_entity_type,source_entity_id,title,description,
    owner_user_id,owner_membership_id,queue_code,assigned_by,status,priority,
    due_at,sla_due_at,metadata
  ) values (
    v_id,p_task_type_id,p_legal_entity_id,p_business_unit_id,p_location_id,
    p_source_domain,p_source_entity_type,p_source_entity_id,p_title,p_description,
    p_owner_user_id,p_owner_membership_id,p_queue_code,v_actor,v_status,v_priority,
    p_due_at,case when v_default_sla is null then null else now()+make_interval(mins=>v_default_sla) end,p_metadata
  );

  insert into tasks.task_events(
    task_id,actor_user_id,event_type,to_status,progress_percent,event_data,request_id,correlation_id
  ) values (
    v_id,v_actor,'CREATED',v_status,0,
    jsonb_build_object(
      'source_domain',p_source_domain,
      'source_entity_type',p_source_entity_type,
      'source_entity_id',p_source_entity_id
    ),
    iam.current_request_id(),iam.current_correlation_id()
  );

  perform audit.write_event(
    'CREATE_TASK',
    'TASKS',
    'TASK',
    v_id,
    null,
    jsonb_build_object(
      'status',v_status,
      'priority',v_priority,
      'source_domain',p_source_domain,
      'source_entity_type',p_source_entity_type,
      'source_entity_id',p_source_entity_id,
      'owner_user_id',p_owner_user_id,
      'owner_membership_id',p_owner_membership_id,
      'queue_code',p_queue_code
    ),
    null,
    'INFO'
  );

  insert into events.outbox(
    event_type,aggregate_domain,aggregate_type,aggregate_id,
    legal_entity_id,business_unit_id,actor_user_id,request_id,correlation_id,payload
  ) values (
    'tasks.task_created','TASKS','TASK',v_id,
    p_legal_entity_id,p_business_unit_id,v_actor,iam.current_request_id(),iam.current_correlation_id(),
    jsonb_build_object(
      'task_id',v_id,
      'source_domain',p_source_domain,
      'source_entity_type',p_source_entity_type,
      'source_entity_id',p_source_entity_id
    )
  );

  return v_id;
end $$;

revoke all on function tasks.create_task(uuid,uuid,text,text,uuid,text,uuid,uuid,text,uuid,uuid,text,smallint,timestamptz,jsonb)
  from public,anon,authenticated;
grant execute on function tasks.create_task(uuid,uuid,text,text,uuid,text,uuid,uuid,text,uuid,uuid,text,smallint,timestamptz,jsonb)
  to app_api;

create or replace function tasks.transition_task(
  p_task_id uuid,
  p_to_status text,
  p_expected_version_no bigint,
  p_progress_percent numeric default null,
  p_comment text default null
)
returns bigint
language plpgsql
security definer
set search_path=''
as $$
declare
  v_actor uuid := iam.current_actor_user_id();
  r tasks.tasks%rowtype;
  v_allowed boolean := false;
  v_new_progress numeric(5,2);
  v_new_version bigint;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;

  select * into r from tasks.tasks where id=p_task_id for update;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  if r.version_no<>p_expected_version_no then raise exception 'CONCURRENCY_CONFLICT'; end if;
  if p_to_status not in ('OPEN','ASSIGNED','IN_PROGRESS','WAITING','COMPLETED','CANCELLED') then
    raise exception 'INVALID_STATE_TRANSITION';
  end if;

  v_allowed := (r.status='OPEN' and p_to_status in ('ASSIGNED','IN_PROGRESS','WAITING','COMPLETED','CANCELLED'))
    or (r.status='ASSIGNED' and p_to_status in ('IN_PROGRESS','WAITING','COMPLETED','CANCELLED'))
    or (r.status='IN_PROGRESS' and p_to_status in ('WAITING','COMPLETED','CANCELLED'))
    or (r.status='WAITING' and p_to_status in ('ASSIGNED','IN_PROGRESS','COMPLETED','CANCELLED'));

  if not v_allowed then raise exception 'INVALID_STATE_TRANSITION'; end if;

  if iam.has_permission('TASK.MANAGE',r.legal_entity_id,r.business_unit_id,r.location_id) then
    null;
  elsif r.owner_user_id=v_actor and p_to_status='COMPLETED'
        and iam.has_permission('TASK.COMPLETE_OWN',r.legal_entity_id,r.business_unit_id,r.location_id) then
    null;
  else
    raise exception 'PERMISSION_DENIED';
  end if;

  v_new_progress := coalesce(
    p_progress_percent,
    case when p_to_status='COMPLETED' then 100 else r.progress_percent end
  );
  if v_new_progress<0 or v_new_progress>100 then raise exception 'VALIDATION_ERROR'; end if;

  v_new_version := p_expected_version_no+1;

  update tasks.tasks
  set status=p_to_status,
      progress_percent=v_new_progress,
      started_at=case when p_to_status='IN_PROGRESS' then coalesce(started_at,now()) else started_at end,
      completed_at=case when p_to_status='COMPLETED' then now() else null end,
      cancelled_at=case when p_to_status='CANCELLED' then now() else null end,
      last_activity_at=now(),
      updated_at=now(),
      updated_by=v_actor,
      version_no=version_no+1
  where id=p_task_id and version_no=p_expected_version_no;

  if not found then raise exception 'CONCURRENCY_CONFLICT'; end if;

  insert into tasks.task_events(
    task_id,actor_user_id,event_type,from_status,to_status,progress_percent,
    comment,request_id,correlation_id
  ) values (
    p_task_id,v_actor,'STATUS_CHANGED',r.status,p_to_status,v_new_progress,
    p_comment,iam.current_request_id(),iam.current_correlation_id()
  );

  perform audit.write_event(
    'TRANSITION_TASK',
    'TASKS',
    'TASK',
    p_task_id,
    jsonb_build_object(
      'status',r.status,
      'progress_percent',r.progress_percent,
      'version_no',r.version_no
    ),
    jsonb_build_object(
      'status',p_to_status,
      'progress_percent',v_new_progress,
      'version_no',v_new_version
    ),
    p_comment,
    'INFO'
  );

  insert into events.outbox(
    event_type,aggregate_domain,aggregate_type,aggregate_id,
    legal_entity_id,business_unit_id,actor_user_id,request_id,correlation_id,payload
  ) values (
    'tasks.task_status_changed','TASKS','TASK',p_task_id,
    r.legal_entity_id,r.business_unit_id,v_actor,iam.current_request_id(),iam.current_correlation_id(),
    jsonb_build_object(
      'task_id',p_task_id,
      'from_status',r.status,
      'to_status',p_to_status,
      'version_no',v_new_version
    )
  );

  return v_new_version;
end $$;

revoke all on function tasks.transition_task(uuid,text,bigint,numeric,text)
  from public,anon,authenticated;
grant execute on function tasks.transition_task(uuid,text,bigint,numeric,text)
  to app_api;
