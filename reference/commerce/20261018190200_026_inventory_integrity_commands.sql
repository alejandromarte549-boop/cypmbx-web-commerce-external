-- CYPMBX FASE 4 — Inventory integrity + command surface

create or replace function inventory.require_physical_product(p_product_id uuid,p_serial_id uuid default null,p_lot_id uuid default null)
returns inventory.products
language plpgsql
security definer
set search_path=''
as $$
declare p inventory.products%rowtype; s inventory.serials%rowtype; l inventory.lots%rowtype;
begin
  select * into p from inventory.products where id=p_product_id;
  if p.id is null or p.status<>'ACTIVE' or p.product_type<>'STOCK' then raise exception 'INVENTORY_PRODUCT_NOT_PHYSICAL_ACTIVE'; end if;
  if p_serial_id is not null then
    if not p.serialized then raise exception 'INVENTORY_SERIAL_NOT_ALLOWED'; end if;
    select * into s from inventory.serials where id=p_serial_id;
    if s.id is null or s.product_id<>p_product_id then raise exception 'INVENTORY_SERIAL_PRODUCT_MISMATCH'; end if;
  end if;
  if p_lot_id is not null then
    if not p.lot_tracked then raise exception 'INVENTORY_LOT_NOT_ALLOWED'; end if;
    select * into l from inventory.lots where id=p_lot_id;
    if l.id is null or l.product_id<>p_product_id then raise exception 'INVENTORY_LOT_PRODUCT_MISMATCH'; end if;
  end if;
  return p;
end $$;
revoke execute on function inventory.require_physical_product(uuid,uuid,uuid) from public,anon,authenticated;

create or replace function inventory.guard_product_tracking()
returns trigger language plpgsql set search_path='' as $$
declare p inventory.products%rowtype;
begin
  select * into p from inventory.products where id=new.product_id;
  if p.id is null then raise exception 'INVENTORY_PRODUCT_NOT_FOUND'; end if;
  if tg_table_name='serials' and not p.serialized then raise exception 'INVENTORY_SERIAL_NOT_ALLOWED'; end if;
  if tg_table_name='lots' and not p.lot_tracked then raise exception 'INVENTORY_LOT_NOT_ALLOWED'; end if;
  return new;
end $$;
create trigger inventory_serial_product_guard before insert or update of product_id on inventory.serials for each row execute function inventory.guard_product_tracking();
create trigger inventory_lot_product_guard before insert or update of product_id on inventory.lots for each row execute function inventory.guard_product_tracking();

create or replace function inventory.guard_movement_line()
returns trigger language plpgsql set search_path='' as $$
declare p inventory.products%rowtype; s inventory.serials%rowtype; l inventory.lots%rowtype;
begin
  select * into p from inventory.products where id=new.product_id;
  if p.id is null or p.status<>'ACTIVE' or p.product_type<>'STOCK' then raise exception 'INVENTORY_PRODUCT_NOT_PHYSICAL_ACTIVE'; end if;
  if new.serial_id is not null then
    if not p.serialized or abs(new.quantity_delta)<>1 then raise exception 'INVENTORY_SERIAL_QUANTITY_INVALID'; end if;
    select * into s from inventory.serials where id=new.serial_id;
    if s.id is null or s.product_id<>new.product_id then raise exception 'INVENTORY_SERIAL_PRODUCT_MISMATCH'; end if;
  elsif p.serialized then
    raise exception 'INVENTORY_SERIAL_REQUIRED';
  end if;
  if new.lot_id is not null then
    select * into l from inventory.lots where id=new.lot_id;
    if l.id is null or l.product_id<>new.product_id then raise exception 'INVENTORY_LOT_PRODUCT_MISMATCH'; end if;
  elsif p.lot_tracked then
    raise exception 'INVENTORY_LOT_REQUIRED';
  end if;
  return new;
end $$;
create trigger inventory_movement_line_guard before insert or update on inventory.stock_movement_lines for each row execute function inventory.guard_movement_line();

create or replace function inventory.guard_reservation_line()
returns trigger language plpgsql set search_path='' as $$
declare p inventory.products%rowtype; s inventory.serials%rowtype; l inventory.lots%rowtype;
begin
  select * into p from inventory.products where id=new.product_id;
  if p.id is null or p.status<>'ACTIVE' or p.product_type<>'STOCK' then raise exception 'INVENTORY_PRODUCT_NOT_PHYSICAL_ACTIVE'; end if;
  if new.serial_id is not null then
    if not p.serialized or new.quantity<>1 then raise exception 'INVENTORY_SERIAL_QUANTITY_INVALID'; end if;
    select * into s from inventory.serials where id=new.serial_id;
    if s.id is null or s.product_id<>new.product_id then raise exception 'INVENTORY_SERIAL_PRODUCT_MISMATCH'; end if;
  elsif p.serialized then
    raise exception 'INVENTORY_SERIAL_REQUIRED';
  end if;
  if new.lot_id is not null then
    select * into l from inventory.lots where id=new.lot_id;
    if l.id is null or l.product_id<>new.product_id then raise exception 'INVENTORY_LOT_PRODUCT_MISMATCH'; end if;
  elsif p.lot_tracked then
    raise exception 'INVENTORY_LOT_REQUIRED';
  end if;
  return new;
end $$;
create trigger inventory_reservation_line_guard before insert or update on inventory.reservation_lines for each row execute function inventory.guard_reservation_line();

create or replace function inventory.block_immutable_row()
returns trigger language plpgsql set search_path='' as $$
begin
  if coalesce(current_setting('app.inventory_internal_write',true),'off')<>'on' then
    raise exception 'INVENTORY_IMMUTABLE';
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end $$;
create trigger inventory_cost_versions_immutable before update or delete on inventory.cost_versions for each row execute function inventory.block_immutable_row();
create trigger inventory_serial_history_immutable before update or delete on inventory.serial_history for each row execute function inventory.block_immutable_row();
create trigger inventory_movement_lines_immutable before update or delete on inventory.stock_movement_lines for each row execute function inventory.block_immutable_row();
create trigger inventory_stock_movements_immutable before update or delete on inventory.stock_movements for each row execute function inventory.block_immutable_row();
create trigger inventory_stock_balances_controlled before insert or update or delete on inventory.stock_balances for each row execute function inventory.block_immutable_row();

create or replace function inventory.emit_event(p_event_type text,p_aggregate_type text,p_aggregate_id uuid,p_legal_entity_id uuid,p_business_unit_id uuid,p_idempotency_key text,p_payload jsonb)
returns uuid
language plpgsql
security definer
set search_path=''
as $$
declare v_id uuid:=gen_random_uuid();
begin
  insert into events.outbox(id,event_type,schema_version,aggregate_domain,aggregate_type,aggregate_id,legal_entity_id,business_unit_id,actor_user_id,request_id,correlation_id,idempotency_key,payload)
  values(v_id,p_event_type,1,'INVENTORY',p_aggregate_type,p_aggregate_id,p_legal_entity_id,p_business_unit_id,iam.current_actor_user_id(),iam.current_request_id(),iam.current_correlation_id(),p_idempotency_key,p_payload);
  return v_id;
end $$;
revoke execute on function inventory.emit_event(text,text,uuid,uuid,uuid,text,jsonb) from public,anon,authenticated;

create or replace function inventory.post_movement(
  p_legal_entity_id uuid,
  p_business_unit_id uuid,
  p_movement_type text,
  p_movement_number text,
  p_source_domain text,
  p_source_entity_type text,
  p_source_entity_id uuid,
  p_idempotency_key text,
  p_lines jsonb,
  p_reason text default null,
  p_reverses_movement_id uuid default null
)
returns uuid
language plpgsql
security definer
set search_path=''
as $$
declare
  v_actor uuid:=iam.current_actor_user_id(); v_id uuid:=gen_random_uuid(); v_line jsonb; v_no int:=0;
  v_product uuid; v_wh uuid; v_lot uuid; v_serial uuid; v_qty numeric(20,6); v_cost numeric(20,4); v_currency char(3);
  b inventory.stock_balances%rowtype; s inventory.serials%rowtype; v_new numeric(20,6); v_serial_to text;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('INVENTORY.MOVE',p_legal_entity_id,p_business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if p_movement_type not in ('INITIAL','RECEIPT_IN','SALE_OUT','TRANSFER_OUT','TRANSFER_IN','ADJUSTMENT_POSITIVE','ADJUSTMENT_NEGATIVE','CUSTOMER_RETURN','SUPPLIER_RETURN','WRITE_OFF','REVERSAL') then raise exception 'VALIDATION_ERROR'; end if;
  if jsonb_typeof(p_lines)<>'array' or jsonb_array_length(p_lines)=0 then raise exception 'VALIDATION_ERROR: lines'; end if;
  if p_movement_type='REVERSAL' and p_reverses_movement_id is null then raise exception 'VALIDATION_ERROR: reversal'; end if;
  perform set_config('app.inventory_internal_write','on',true);
  insert into inventory.stock_movements(id,legal_entity_id,business_unit_id,movement_type,status,movement_number,source_domain,source_entity_type,source_entity_id,reverses_movement_id,reason,idempotency_key,created_by)
  values(v_id,p_legal_entity_id,p_business_unit_id,p_movement_type,'POSTED',p_movement_number,p_source_domain,p_source_entity_type,p_source_entity_id,p_reverses_movement_id,p_reason,p_idempotency_key,v_actor)
  on conflict (business_unit_id,idempotency_key) do nothing;
  if not found then select id into v_id from inventory.stock_movements where business_unit_id=p_business_unit_id and idempotency_key=p_idempotency_key; return v_id; end if;

  for v_line in select value from jsonb_array_elements(p_lines) loop
    v_no:=v_no+1;
    v_product:=(v_line->>'product_id')::uuid; v_wh:=(v_line->>'warehouse_id')::uuid;
    v_lot:=nullif(v_line->>'lot_id','')::uuid; v_serial:=nullif(v_line->>'serial_id','')::uuid;
    v_qty:=(v_line->>'quantity_delta')::numeric; v_cost:=nullif(v_line->>'unit_cost_snapshot','')::numeric; v_currency:=nullif(v_line->>'currency_code','')::char(3);
    perform inventory.require_physical_product(v_product,v_serial,v_lot);
    if not exists(select 1 from inventory.warehouses w where w.id=v_wh and w.business_unit_id=p_business_unit_id and w.status='ACTIVE') then raise exception 'INVENTORY_WAREHOUSE_INVALID'; end if;
    insert into inventory.stock_balances(product_id,warehouse_id) values(v_product,v_wh) on conflict(product_id,warehouse_id) do nothing;
    select * into b from inventory.stock_balances where product_id=v_product and warehouse_id=v_wh for update;
    v_new:=b.on_hand_qty+v_qty;
    if v_new<0 or v_new<b.reserved_qty then raise exception 'INVENTORY_NEGATIVE_STOCK_BLOCKED'; end if;
    insert into inventory.stock_movement_lines(movement_id,line_no,product_id,warehouse_id,lot_id,serial_id,quantity_delta,unit_cost_snapshot,currency_code,metadata)
    values(v_id,coalesce((v_line->>'line_no')::int,v_no),v_product,v_wh,v_lot,v_serial,v_qty,v_cost,v_currency,coalesce(v_line->'metadata','{}'::jsonb));
    update inventory.stock_balances set on_hand_qty=v_new,last_movement_id=v_id,updated_at=now(),version_no=version_no+1 where id=b.id;
    if v_serial is not null then
      select * into s from inventory.serials where id=v_serial for update;
      if v_qty>0 then
        v_serial_to:=case when p_movement_type='CUSTOMER_RETURN' then 'RETURNED' when p_movement_type='TRANSFER_IN' then 'AVAILABLE' else 'AVAILABLE' end;
      else
        v_serial_to:=case when p_movement_type='SALE_OUT' then 'SOLD' when p_movement_type='TRANSFER_OUT' then 'IN_TRANSIT' when p_movement_type='WRITE_OFF' then 'SCRAPPED' else s.status end;
      end if;
      update inventory.serials set status=v_serial_to,current_warehouse_id=case when v_qty<0 and p_movement_type in ('SALE_OUT','WRITE_OFF') then null else v_wh end,updated_at=now(),updated_by=v_actor,version_no=version_no+1 where id=v_serial;
      insert into inventory.serial_history(serial_id,from_status,to_status,from_warehouse_id,to_warehouse_id,movement_id,source_domain,source_entity_type,source_entity_id,actor_user_id)
      values(v_serial,s.status,v_serial_to,s.current_warehouse_id,case when v_qty<0 and p_movement_type in ('SALE_OUT','WRITE_OFF') then null else v_wh end,v_id,p_source_domain,p_source_entity_type,p_source_entity_id,v_actor);
    end if;
  end loop;
  perform audit.write_event('POST_MOVEMENT','INVENTORY','STOCK_MOVEMENT',v_id,null,jsonb_build_object('movement_type',p_movement_type,'movement_number',p_movement_number),p_reason,'INFO');
  perform inventory.emit_event('inventory.movement.posted.v1','STOCK_MOVEMENT',v_id,p_legal_entity_id,p_business_unit_id,p_idempotency_key,jsonb_build_object('movement_id',v_id,'movement_type',p_movement_type));
  perform inventory.emit_event('inventory.stock.changed.v1','STOCK_MOVEMENT',v_id,p_legal_entity_id,p_business_unit_id,p_idempotency_key,jsonb_build_object('movement_id',v_id));
  return v_id;
end $$;

create or replace function inventory.reverse_movement(p_movement_id uuid,p_movement_number text,p_idempotency_key text,p_reason text)
returns uuid
language plpgsql
security definer
set search_path=''
as $$
declare r inventory.stock_movements%rowtype; v_lines jsonb; v_rev uuid;
begin
  select * into r from inventory.stock_movements where id=p_movement_id for update;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  if r.status<>'POSTED' or r.movement_type='REVERSAL' then raise exception 'INVENTORY_MOVEMENT_NOT_REVERSIBLE'; end if;
  if exists(select 1 from inventory.stock_movements where reverses_movement_id=r.id) then raise exception 'INVENTORY_MOVEMENT_ALREADY_REVERSED'; end if;
  select jsonb_agg(jsonb_build_object('line_no',line_no,'product_id',product_id,'warehouse_id',warehouse_id,'lot_id',lot_id,'serial_id',serial_id,'quantity_delta',-quantity_delta,'unit_cost_snapshot',unit_cost_snapshot,'currency_code',currency_code,'metadata',metadata) order by line_no) into v_lines from inventory.stock_movement_lines where movement_id=r.id;
  v_rev:=inventory.post_movement(r.legal_entity_id,r.business_unit_id,'REVERSAL',p_movement_number,'INVENTORY','STOCK_MOVEMENT',r.id,p_idempotency_key,v_lines,p_reason,r.id);
  perform set_config('app.inventory_internal_write','on',true);
  update inventory.stock_movements set status='REVERSED' where id=r.id;
  perform inventory.emit_event('inventory.movement.reversed.v1','STOCK_MOVEMENT',r.id,r.legal_entity_id,r.business_unit_id,p_idempotency_key,jsonb_build_object('movement_id',r.id,'reversal_movement_id',v_rev));
  return v_rev;
end $$;

create or replace function inventory.create_reservation(
  p_business_unit_id uuid,p_party_id uuid,p_reservation_type text,p_source_domain text,p_source_entity_type text,p_source_entity_id uuid,
  p_expires_at timestamptz,p_idempotency_key text,p_lines jsonb
)
returns uuid
language plpgsql
security definer
set search_path=''
as $$
declare
  v_actor uuid:=iam.current_actor_user_id(); v_id uuid:=gen_random_uuid(); v_line jsonb; v_no int:=0; v_product uuid; v_wh uuid; v_lot uuid; v_serial uuid; v_qty numeric(20,6);
  b inventory.stock_balances%rowtype; s inventory.serials%rowtype; w inventory.warehouses%rowtype;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('INVENTORY.RESERVE',null,p_business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if p_reservation_type not in ('TEMPORARY_SALE','LAYAWAY','MANUAL_APPROVED') then raise exception 'VALIDATION_ERROR'; end if;
  if p_reservation_type='TEMPORARY_SALE' and (p_expires_at is null or p_expires_at<=now()) then raise exception 'VALIDATION_ERROR: expires_at'; end if;
  if jsonb_typeof(p_lines)<>'array' or jsonb_array_length(p_lines)=0 then raise exception 'VALIDATION_ERROR: lines'; end if;
  insert into inventory.reservations(id,business_unit_id,party_id,reservation_type,status,source_domain,source_entity_type,source_entity_id,expires_at,created_by,idempotency_key)
  values(v_id,p_business_unit_id,p_party_id,p_reservation_type,'ACTIVE',p_source_domain,p_source_entity_type,p_source_entity_id,p_expires_at,v_actor,p_idempotency_key)
  on conflict(business_unit_id,idempotency_key) do nothing;
  if not found then select id into v_id from inventory.reservations where business_unit_id=p_business_unit_id and idempotency_key=p_idempotency_key; return v_id; end if;
  perform set_config('app.inventory_internal_write','on',true);
  for v_line in select value from jsonb_array_elements(p_lines) loop
    v_no:=v_no+1; v_product:=(v_line->>'product_id')::uuid; v_wh:=(v_line->>'warehouse_id')::uuid; v_lot:=nullif(v_line->>'lot_id','')::uuid; v_serial:=nullif(v_line->>'serial_id','')::uuid; v_qty:=(v_line->>'quantity')::numeric;
    perform inventory.require_physical_product(v_product,v_serial,v_lot);
    select * into w from inventory.warehouses where id=v_wh and business_unit_id=p_business_unit_id and status='ACTIVE';
    if w.id is null or not w.allows_sales then raise exception 'INVENTORY_WAREHOUSE_INVALID'; end if;
    select * into b from inventory.stock_balances where product_id=v_product and warehouse_id=v_wh for update;
    if b.id is null or b.on_hand_qty-b.reserved_qty<v_qty then raise exception 'INVENTORY_INSUFFICIENT_AVAILABLE'; end if;
    if v_serial is not null then
      select * into s from inventory.serials where id=v_serial for update;
      if s.status<>'AVAILABLE' or s.current_warehouse_id<>v_wh then raise exception 'INVENTORY_SERIAL_ALREADY_RESERVED'; end if;
      if exists(select 1 from inventory.reservation_lines rl join inventory.reservations rr on rr.id=rl.reservation_id where rl.serial_id=v_serial and rr.status='ACTIVE') then raise exception 'INVENTORY_SERIAL_ALREADY_RESERVED'; end if;
      update inventory.serials set status='RESERVED',updated_at=now(),updated_by=v_actor,version_no=version_no+1 where id=v_serial;
      insert into inventory.serial_history(serial_id,from_status,to_status,from_warehouse_id,to_warehouse_id,source_domain,source_entity_type,source_entity_id,actor_user_id)
      values(v_serial,s.status,'RESERVED',s.current_warehouse_id,s.current_warehouse_id,p_source_domain,p_source_entity_type,p_source_entity_id,v_actor);
    end if;
    insert into inventory.reservation_lines(reservation_id,line_no,product_id,warehouse_id,lot_id,serial_id,quantity)
    values(v_id,coalesce((v_line->>'line_no')::int,v_no),v_product,v_wh,v_lot,v_serial,v_qty);
    update inventory.stock_balances set reserved_qty=reserved_qty+v_qty,updated_at=now(),version_no=version_no+1 where id=b.id;
  end loop;
  perform audit.write_event('CREATE_RESERVATION','INVENTORY','RESERVATION',v_id,null,jsonb_build_object('type',p_reservation_type,'expires_at',p_expires_at),null,'INFO');
  perform inventory.emit_event('inventory.reservation.created.v1','RESERVATION',v_id,null,p_business_unit_id,p_idempotency_key,jsonb_build_object('reservation_id',v_id,'reservation_type',p_reservation_type,'expires_at',p_expires_at));
  return v_id;
end $$;

create or replace function inventory.transition_reservation(p_reservation_id uuid,p_action text,p_expected_version_no bigint,p_reason text default null)
returns bigint
language plpgsql
security definer
set search_path=''
as $$
declare r inventory.reservations%rowtype; l inventory.reservation_lines%rowtype; b inventory.stock_balances%rowtype; s inventory.serials%rowtype; v_actor uuid:=iam.current_actor_user_id(); v_to text; v_event text;
begin
  select * into r from inventory.reservations where id=p_reservation_id for update;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  if r.version_no<>p_expected_version_no then raise exception 'CONCURRENCY_CONFLICT'; end if;
  if r.status<>'ACTIVE' then raise exception 'INVALID_STATE_TRANSITION'; end if;
  if p_action='CONSUME' then v_to:='CONSUMED'; v_event:='inventory.reservation.consumed.v1';
  elsif p_action='RELEASE' then v_to:='RELEASED'; v_event:='inventory.reservation.released.v1';
  elsif p_action='EXPIRE' then v_to:='EXPIRED'; v_event:='inventory.reservation.expired.v1';
  elsif p_action='CANCEL' then v_to:='CANCELLED'; v_event:='inventory.reservation.released.v1';
  else raise exception 'INVALID_STATE_TRANSITION'; end if;
  if p_action='EXPIRE' then
    if session_user<>'app_worker' and (v_actor is null or not iam.has_permission('INVENTORY.RESERVE',null,r.business_unit_id,null)) then raise exception 'PERMISSION_DENIED'; end if;
    if r.expires_at is null or r.expires_at>now() then raise exception 'RESERVATION_NOT_EXPIRED'; end if;
  else
    if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
    if not iam.has_permission('INVENTORY.RESERVE',null,r.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  end if;
  perform set_config('app.inventory_internal_write','on',true);
  for l in select * from inventory.reservation_lines where reservation_id=r.id order by line_no loop
    select * into b from inventory.stock_balances where product_id=l.product_id and warehouse_id=l.warehouse_id for update;
    if b.id is null or b.reserved_qty<l.quantity-l.consumed_qty then raise exception 'INVENTORY_RESERVATION_BALANCE_CORRUPT'; end if;
    update inventory.stock_balances set reserved_qty=reserved_qty-(l.quantity-l.consumed_qty),updated_at=now(),version_no=version_no+1 where id=b.id;
    if p_action='CONSUME' then update inventory.reservation_lines set consumed_qty=quantity where id=l.id; end if;
    if l.serial_id is not null then
      select * into s from inventory.serials where id=l.serial_id for update;
      if s.status='RESERVED' then
        update inventory.serials set status='AVAILABLE',updated_at=now(),updated_by=v_actor,version_no=version_no+1 where id=s.id;
        insert into inventory.serial_history(serial_id,from_status,to_status,from_warehouse_id,to_warehouse_id,source_domain,source_entity_type,source_entity_id,actor_user_id)
        values(s.id,s.status,'AVAILABLE',s.current_warehouse_id,s.current_warehouse_id,'INVENTORY','RESERVATION',r.id,v_actor);
      end if;
    end if;
  end loop;
  update inventory.reservations set status=v_to,updated_at=now(),updated_by=v_actor,released_at=case when v_to in ('RELEASED','EXPIRED','CANCELLED') then now() else released_at end,released_by=case when v_to in ('RELEASED','CANCELLED') then v_actor else released_by end,consumed_at=case when v_to='CONSUMED' then now() else consumed_at end,reason=coalesce(p_reason,reason),version_no=version_no+1 where id=r.id;
  perform audit.write_event(p_action||'_RESERVATION','INVENTORY','RESERVATION',r.id,jsonb_build_object('status',r.status),jsonb_build_object('status',v_to),p_reason,'INFO');
  perform inventory.emit_event(v_event,'RESERVATION',r.id,null,r.business_unit_id,r.idempotency_key,jsonb_build_object('reservation_id',r.id,'status',v_to));
  return r.version_no+1;
end $$;

create or replace function inventory.extend_reservation(p_reservation_id uuid,p_new_expires_at timestamptz,p_expected_version_no bigint,p_reason text)
returns bigint language plpgsql security definer set search_path='' as $$
declare r inventory.reservations%rowtype; v_actor uuid:=iam.current_actor_user_id();
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into r from inventory.reservations where id=p_reservation_id for update;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  if r.version_no<>p_expected_version_no then raise exception 'CONCURRENCY_CONFLICT'; end if;
  if r.status<>'ACTIVE' or p_new_expires_at<=now() or (r.expires_at is not null and p_new_expires_at<=r.expires_at) then raise exception 'INVALID_STATE_TRANSITION'; end if;
  if not iam.has_permission('INVENTORY.RESERVE',null,r.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  update inventory.reservations set expires_at=p_new_expires_at,updated_at=now(),updated_by=v_actor,reason=coalesce(p_reason,reason),version_no=version_no+1 where id=r.id;
  perform audit.write_event('EXTEND_RESERVATION','INVENTORY','RESERVATION',r.id,jsonb_build_object('expires_at',r.expires_at),jsonb_build_object('expires_at',p_new_expires_at),p_reason,'INFO');
  perform inventory.emit_event('inventory.reservation.extended.v1','RESERVATION',r.id,null,r.business_unit_id,r.idempotency_key,jsonb_build_object('reservation_id',r.id,'expires_at',p_new_expires_at));
  return r.version_no+1;
end $$;

revoke execute on function inventory.post_movement(uuid,uuid,text,text,text,text,uuid,text,jsonb,text,uuid) from public,anon,authenticated;
revoke execute on function inventory.reverse_movement(uuid,text,text,text) from public,anon,authenticated;
revoke execute on function inventory.create_reservation(uuid,uuid,text,text,text,uuid,timestamptz,text,jsonb) from public,anon,authenticated;
revoke execute on function inventory.transition_reservation(uuid,text,bigint,text) from public,anon,authenticated;
revoke execute on function inventory.extend_reservation(uuid,timestamptz,bigint,text) from public,anon,authenticated;
grant execute on function inventory.post_movement(uuid,uuid,text,text,text,text,uuid,text,jsonb,text,uuid) to app_api;
grant execute on function inventory.reverse_movement(uuid,text,text,text) to app_api;
grant execute on function inventory.create_reservation(uuid,uuid,text,text,text,uuid,timestamptz,text,jsonb) to app_api;
grant execute on function inventory.transition_reservation(uuid,text,bigint,text) to app_api,app_worker;
grant execute on function inventory.extend_reservation(uuid,timestamptz,bigint,text) to app_api;
