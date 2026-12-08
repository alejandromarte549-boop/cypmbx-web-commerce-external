-- CYPMBX FASE 4 — BP / Pricing command surface and integrity

create or replace function bp.emit_event(
  p_event_type text,p_aggregate_type text,p_aggregate_id uuid,p_business_unit_id uuid,p_idempotency_key text,p_payload jsonb
) returns uuid language plpgsql security definer set search_path=''
as $$
declare v_id uuid:=gen_random_uuid(); begin
  insert into events.outbox(id,event_type,schema_version,aggregate_domain,aggregate_type,aggregate_id,business_unit_id,actor_user_id,request_id,correlation_id,idempotency_key,payload)
  values(v_id,p_event_type,1,'BP',p_aggregate_type,p_aggregate_id,p_business_unit_id,iam.current_actor_user_id(),iam.current_request_id(),iam.current_correlation_id(),p_idempotency_key,p_payload);
  return v_id;
end $$;
revoke all on function bp.emit_event(text,text,uuid,uuid,text,jsonb) from public,anon,authenticated;

create or replace function bp.block_append_only()
returns trigger language plpgsql set search_path=''
as $$ begin raise exception 'BP_IMMUTABLE'; end $$;

create or replace function bp.guard_profile_version_immutable()
returns trigger language plpgsql set search_path=''
as $$ begin
  if tg_op='DELETE' and old.status in ('PUBLISHED','RETIRED') then raise exception 'BP_PROFILE_VERSION_IMMUTABLE'; end if;
  if tg_op='UPDATE' and old.status='PUBLISHED' then
    if new.status='RETIRED'
       and new.profile_id=old.profile_id and new.version_no=old.version_no
       and new.opening_pct=old.opening_pct and new.closing_pct=old.closing_pct
       and new.rounding_mode=old.rounding_mode and new.rounding_increment=old.rounding_increment
       and new.valid_from=old.valid_from and new.valid_to is not distinct from old.valid_to
       and new.rules_json=old.rules_json and new.published_at=old.published_at
       and new.published_by=old.published_by and new.created_at=old.created_at
       and new.created_by is not distinct from old.created_by
    then return new; end if;
    raise exception 'BP_PROFILE_VERSION_IMMUTABLE';
  end if;
  if tg_op='UPDATE' and old.status='RETIRED' then raise exception 'BP_PROFILE_VERSION_IMMUTABLE'; end if;
  if tg_op='DELETE' then return old; end if; return new;
end $$;
create trigger bp_profile_versions_immutable before update or delete on bp.profile_versions for each row execute function bp.guard_profile_version_immutable();

create trigger bp_price_levels_immutable before update or delete on bp.price_levels for each row execute function bp.block_append_only();
create trigger bp_sales_tracking_immutable before update or delete on bp.sales_tracking for each row execute function bp.block_append_only();

create or replace function bp.guard_published_snapshot()
returns trigger language plpgsql set search_path=''
as $$ begin
  if old.status='PUBLISHED' then raise exception 'BP_PUBLISHED_SNAPSHOT_IMMUTABLE'; end if;
  if tg_op='DELETE' then return old; end if; return new;
end $$;
create trigger bp_model_cycles_published_guard before update or delete on bp.model_cycles for each row execute function bp.guard_published_snapshot();
create trigger bp_cost_simulations_published_guard before update or delete on bp.cost_simulations for each row execute function bp.guard_published_snapshot();
create trigger bp_supplier_analysis_published_guard before update or delete on bp.supplier_analysis for each row execute function bp.guard_published_snapshot();

create or replace function bp.publish_profile_version(p_profile_version_id uuid)
returns uuid language plpgsql security definer set search_path=''
as $$
declare v bp.profile_versions%rowtype; pr bp.profiles%rowtype; v_actor uuid:=iam.current_actor_user_id(); begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v from bp.profile_versions where id=p_profile_version_id for update;
  if v.id is null then raise exception 'NOT_FOUND'; end if;
  select * into pr from bp.profiles where id=v.profile_id for update;
  if not iam.has_permission('BP.CONFIG.MANAGE',null,pr.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if v.status<>'DRAFT' then raise exception 'BP_PROFILE_VERSION_INVALID_STATE'; end if;
  if not exists(select 1 from bp.price_levels pl join bp.product_assignments pa on pa.id=pl.product_assignment_id where pl.profile_version_id=v.id) then
    -- A profile may be published before assignments exist; no materialized prices required at profile level.
    null;
  end if;
  update bp.profile_versions
     set status='RETIRED'
   where profile_id=v.profile_id and status='PUBLISHED' and id<>v.id;
  update bp.profile_versions set status='PUBLISHED',published_at=now(),published_by=v_actor where id=v.id;
  update bp.profiles set current_profile_version_id=v.id,updated_at=now(),updated_by=v_actor where id=pr.id;
  perform audit.write_event('PUBLISH_BP_PROFILE_VERSION','BP','PROFILE_VERSION',v.id,jsonb_build_object('status',v.status),jsonb_build_object('status','PUBLISHED','version_no',v.version_no),null,'INFO');
  perform bp.emit_event('bp.profile_version.published.v1','PROFILE_VERSION',v.id,pr.business_unit_id,'bp:profile_version:publish:'||v.id::text,jsonb_build_object('profile_id',pr.id,'profile_version_id',v.id,'version_no',v.version_no));
  return v.id;
end $$;

create or replace function bp.transition_product_assignment(p_assignment_id uuid,p_to_status text,p_reason text default null)
returns uuid language plpgsql security definer set search_path=''
as $$
declare a bp.product_assignments%rowtype; p inventory.products%rowtype; v_actor uuid:=iam.current_actor_user_id(); v_ok boolean:=false; begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into a from bp.product_assignments where id=p_assignment_id for update;
  if a.id is null then raise exception 'NOT_FOUND'; end if;
  select * into p from inventory.products where id=a.product_id;
  if not iam.has_permission('BP.ASSIGNMENTS.MANAGE',null,p.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  v_ok := case a.status
    when 'NEW' then p_to_status in ('TESTING','REQUIRES_ADJUSTMENT')
    when 'TESTING' then p_to_status in ('EVALUATING','REQUIRES_ADJUSTMENT')
    when 'EVALUATING' then p_to_status in ('VALIDATED','REQUIRES_ADJUSTMENT')
    when 'VALIDATED' then p_to_status in ('REQUIRES_ADJUSTMENT','DISCONTINUED')
    when 'REQUIRES_ADJUSTMENT' then p_to_status in ('TESTING','EVALUATING','VALIDATED','DISCONTINUED')
    else false end;
  if not v_ok then raise exception 'BP_ASSIGNMENT_INVALID_STATE'; end if;
  update bp.product_assignments set status=p_to_status,updated_at=now(),updated_by=v_actor,version_no=version_no+1,
    valid_to=case when p_to_status='DISCONTINUED' then coalesce(valid_to,now()) else valid_to end
  where id=a.id;
  perform audit.write_event('TRANSITION_BP_ASSIGNMENT','BP','PRODUCT_ASSIGNMENT',a.id,jsonb_build_object('status',a.status),jsonb_build_object('status',p_to_status),p_reason,'INFO');
  perform bp.emit_event('bp.product_assignment.changed.v1','PRODUCT_ASSIGNMENT',a.id,p.business_unit_id,'bp:assignment:'||a.id::text||':'||p_to_status,jsonb_build_object('product_assignment_id',a.id,'product_id',a.product_id,'from_status',a.status,'to_status',p_to_status));
  return a.id;
end $$;

create or replace function bp.request_price_authorization(
  p_business_unit_id uuid,p_product_assignment_id uuid,p_price_level_id uuid,p_operation_type text,p_operation_ref text,p_requested_price numeric,p_idempotency_key text,p_seller_profile_id uuid default null,p_expires_at timestamptz default null,p_reason text default null
) returns uuid language plpgsql security definer set search_path=''
as $$
declare a bp.product_assignments%rowtype; pr bp.profiles%rowtype; pl bp.price_levels%rowtype; prod inventory.products%rowtype; v_actor uuid:=iam.current_actor_user_id(); v_id uuid:=gen_random_uuid(); v_perm text; begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('BP.AUTH.REQUEST',null,p_business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  select * into a from bp.product_assignments where id=p_product_assignment_id;
  if a.id is null or a.status not in ('VALIDATED','EVALUATING','TESTING') or (a.valid_to is not null and a.valid_to<=now()) then raise exception 'BP_ASSIGNMENT_INVALID'; end if;
  select * into prod from inventory.products where id=a.product_id;
  if prod.business_unit_id<>p_business_unit_id or prod.status<>'ACTIVE' then raise exception 'BP_ASSIGNMENT_INVALID'; end if;
  select * into pr from bp.profiles where id=a.profile_id;
  if pr.business_unit_id<>p_business_unit_id or pr.status<>'ACTIVE' then raise exception 'BP_ASSIGNMENT_INVALID'; end if;
  select * into pl from bp.price_levels where id=p_price_level_id and product_assignment_id=a.id;
  if pl.id is null or pl.price_level<6 or pl.price_level>10 then raise exception 'BP_AUTHORIZATION_REQUIRED'; end if;
  if p_requested_price is distinct from pl.final_price then raise exception 'BP_PRICE_OUTSIDE_POLICY'; end if;
  v_perm:=case when pl.price_level between 6 and 8 then 'BP.AUTH.LIDER' else 'BP.AUTH.GERENCIA' end;
  insert into bp.price_authorizations(id,business_unit_id,product_assignment_id,price_level_id,seller_profile_id,operation_type,operation_ref,requested_price,final_price,required_permission_code,status,requested_by,expires_at,idempotency_key,reason)
  values(v_id,p_business_unit_id,a.id,pl.id,p_seller_profile_id,p_operation_type,p_operation_ref,p_requested_price,pl.final_price,v_perm,'REQUESTED',v_actor,p_expires_at,p_idempotency_key,p_reason)
  on conflict(business_unit_id,idempotency_key) do nothing;
  if not found then select id into v_id from bp.price_authorizations where business_unit_id=p_business_unit_id and idempotency_key=p_idempotency_key; return v_id; end if;
  perform audit.write_event('REQUEST_BP_PRICE_AUTHORIZATION','BP','PRICE_AUTHORIZATION',v_id,null,jsonb_build_object('price_level',pl.price_level,'final_price',pl.final_price,'required_permission',v_perm),p_reason,'INFO');
  perform bp.emit_event('bp.price_authorization.requested.v1','PRICE_AUTHORIZATION',v_id,p_business_unit_id,p_idempotency_key,jsonb_build_object('price_authorization_id',v_id,'product_assignment_id',a.id,'price_level',pl.price_level,'operation_type',p_operation_type,'operation_ref',p_operation_ref));
  return v_id;
end $$;

create or replace function bp.approve_price_authorization(p_authorization_id uuid,p_reason text default null)
returns uuid language plpgsql security definer set search_path=''
as $$
declare a bp.price_authorizations%rowtype; v_actor uuid:=iam.current_actor_user_id(); begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into a from bp.price_authorizations where id=p_authorization_id for update;
  if a.id is null then raise exception 'NOT_FOUND'; end if;
  if a.status<>'REQUESTED' then raise exception 'BP_AUTHORIZATION_INVALID_STATE'; end if;
  if a.expires_at is not null and a.expires_at<=now() then
    update bp.price_authorizations set status='EXPIRED' where id=a.id;
    raise exception 'BP_AUTHORIZATION_EXPIRED';
  end if;
  if not iam.has_permission(a.required_permission_code,null,a.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  update bp.price_authorizations set status='APPROVED',decided_at=now(),decided_by=v_actor,reason=coalesce(p_reason,reason) where id=a.id;
  perform audit.write_event('APPROVE_BP_PRICE_AUTHORIZATION','BP','PRICE_AUTHORIZATION',a.id,jsonb_build_object('status',a.status),jsonb_build_object('status','APPROVED'),p_reason,'INFO');
  perform bp.emit_event('bp.price_authorization.approved.v1','PRICE_AUTHORIZATION',a.id,a.business_unit_id,a.idempotency_key||':approve',jsonb_build_object('price_authorization_id',a.id,'operation_type',a.operation_type,'operation_ref',a.operation_ref));
  return a.id;
end $$;

create or replace function bp.reject_price_authorization(p_authorization_id uuid,p_reason text)
returns uuid language plpgsql security definer set search_path=''
as $$
declare a bp.price_authorizations%rowtype; v_actor uuid:=iam.current_actor_user_id(); begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into a from bp.price_authorizations where id=p_authorization_id for update;
  if a.id is null then raise exception 'NOT_FOUND'; end if;
  if a.status<>'REQUESTED' then raise exception 'BP_AUTHORIZATION_INVALID_STATE'; end if;
  if not iam.has_permission(a.required_permission_code,null,a.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  update bp.price_authorizations set status='REJECTED',decided_at=now(),decided_by=v_actor,reason=p_reason where id=a.id;
  perform audit.write_event('REJECT_BP_PRICE_AUTHORIZATION','BP','PRICE_AUTHORIZATION',a.id,jsonb_build_object('status',a.status),jsonb_build_object('status','REJECTED'),p_reason,'WARN');
  perform bp.emit_event('bp.price_authorization.rejected.v1','PRICE_AUTHORIZATION',a.id,a.business_unit_id,a.idempotency_key||':reject',jsonb_build_object('price_authorization_id',a.id));
  return a.id;
end $$;

create or replace function bp.consume_price_authorization(p_authorization_id uuid,p_operation_type text,p_operation_ref text,p_idempotency_key text)
returns uuid language plpgsql security definer set search_path=''
as $$
declare a bp.price_authorizations%rowtype; v_actor uuid:=iam.current_actor_user_id(); begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into a from bp.price_authorizations where id=p_authorization_id for update;
  if a.id is null then raise exception 'NOT_FOUND'; end if;
  if not iam.has_permission('BP.PRICES.SELECT',null,a.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if a.status='USED' then return a.id; end if;
  if a.status<>'APPROVED' then raise exception 'BP_AUTHORIZATION_REQUIRED'; end if;
  if a.expires_at is not null and a.expires_at<=now() then
    update bp.price_authorizations set status='EXPIRED' where id=a.id;
    raise exception 'BP_AUTHORIZATION_EXPIRED';
  end if;
  if a.operation_type<>p_operation_type or a.operation_ref<>p_operation_ref then raise exception 'BP_AUTHORIZATION_OPERATION_MISMATCH'; end if;
  update bp.price_authorizations set status='USED',used_at=now() where id=a.id;
  perform audit.write_event('CONSUME_BP_PRICE_AUTHORIZATION','BP','PRICE_AUTHORIZATION',a.id,jsonb_build_object('status','APPROVED'),jsonb_build_object('status','USED'),null,'INFO');
  perform bp.emit_event('bp.price_authorization.used.v1','PRICE_AUTHORIZATION',a.id,a.business_unit_id,p_idempotency_key,jsonb_build_object('price_authorization_id',a.id,'operation_type',a.operation_type,'operation_ref',a.operation_ref));
  return a.id;
end $$;

create or replace function bp.expire_price_authorizations(p_limit integer default 500)
returns integer language plpgsql security definer set search_path=''
as $$
declare r record; v_count integer:=0; begin
  for r in
    select id,business_unit_id,idempotency_key from bp.price_authorizations
    where status in ('REQUESTED','APPROVED') and expires_at is not null and expires_at<=now()
    order by expires_at for update skip locked limit greatest(1,least(p_limit,5000))
  loop
    update bp.price_authorizations set status='EXPIRED' where id=r.id;
    perform bp.emit_event('bp.price_authorization.expired.v1','PRICE_AUTHORIZATION',r.id,r.business_unit_id,r.idempotency_key||':expire',jsonb_build_object('price_authorization_id',r.id));
    v_count:=v_count+1;
  end loop;
  return v_count;
end $$;

revoke all on function bp.publish_profile_version(uuid) from public,anon,authenticated;
revoke all on function bp.transition_product_assignment(uuid,text,text) from public,anon,authenticated;
revoke all on function bp.request_price_authorization(uuid,uuid,uuid,text,text,numeric,text,uuid,timestamptz,text) from public,anon,authenticated;
revoke all on function bp.approve_price_authorization(uuid,text) from public,anon,authenticated;
revoke all on function bp.reject_price_authorization(uuid,text) from public,anon,authenticated;
revoke all on function bp.consume_price_authorization(uuid,text,text,text) from public,anon,authenticated;
revoke all on function bp.expire_price_authorizations(integer) from public,anon,authenticated;

grant execute on function bp.publish_profile_version(uuid) to app_api;
grant execute on function bp.transition_product_assignment(uuid,text,text) to app_api;
grant execute on function bp.request_price_authorization(uuid,uuid,uuid,text,text,numeric,text,uuid,timestamptz,text) to app_api;
grant execute on function bp.approve_price_authorization(uuid,text) to app_api;
grant execute on function bp.reject_price_authorization(uuid,text) to app_api;
grant execute on function bp.consume_price_authorization(uuid,text,text,text) to app_api;
grant execute on function bp.expire_price_authorizations(integer) to app_worker;
