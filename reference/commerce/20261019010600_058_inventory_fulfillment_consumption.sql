-- CYPMBX FASE 4 — line-level reservation consumption for Sales Fulfillment

create or replace function inventory.consume_reservation_for_fulfillment(
  p_reservation_id uuid,p_fulfillment_id uuid,p_lines jsonb,p_idempotency_key text
) returns uuid language plpgsql security definer set search_path=''
as $$
declare
  r inventory.reservations%rowtype; rl inventory.reservation_lines%rowtype; b inventory.stock_balances%rowtype; s inventory.serials%rowtype;
  x jsonb; v_actor uuid:=iam.current_actor_user_id(); v_qty numeric; v_line_id uuid; v_remaining numeric; v_all_consumed boolean;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into r from inventory.reservations where id=p_reservation_id for update;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  if r.status='CONSUMED' then return r.id; end if;
  if r.status<>'ACTIVE' then raise exception 'INVALID_STATE_TRANSITION'; end if;
  if not iam.has_permission('INVENTORY.RESERVE',null,r.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if jsonb_typeof(p_lines)<>'array' or jsonb_array_length(p_lines)=0 or nullif(btrim(coalesce(p_idempotency_key,'')),'') is null then raise exception 'VALIDATION_ERROR'; end if;
  perform set_config('app.inventory_internal_write','on',true);
  for x in select value from jsonb_array_elements(p_lines) loop
    v_line_id:=(x->>'reservation_line_id')::uuid; v_qty:=(x->>'quantity')::numeric;
    if v_qty<=0 then raise exception 'VALIDATION_ERROR: quantity'; end if;
    select * into rl from inventory.reservation_lines where id=v_line_id and reservation_id=r.id for update;
    if rl.id is null then raise exception 'NOT_FOUND'; end if;
    v_remaining:=rl.quantity-rl.consumed_qty;
    if v_qty>v_remaining then raise exception 'FULFILLMENT_EXCEEDS_ORDER_QTY'; end if;
    select * into b from inventory.stock_balances where product_id=rl.product_id and warehouse_id=rl.warehouse_id for update;
    if b.id is null or b.reserved_qty<v_qty then raise exception 'INVENTORY_RESERVATION_BALANCE_CORRUPT'; end if;
    update inventory.reservation_lines set consumed_qty=consumed_qty+v_qty where id=rl.id;
    update inventory.stock_balances set reserved_qty=reserved_qty-v_qty,updated_at=now(),version_no=version_no+1 where id=b.id;
    if rl.serial_id is not null then
      select * into s from inventory.serials where id=rl.serial_id for update;
      if s.status='RESERVED' then
        update inventory.serials set status='AVAILABLE',updated_at=now(),updated_by=v_actor,version_no=version_no+1 where id=s.id;
        insert into inventory.serial_history(serial_id,from_status,to_status,from_warehouse_id,to_warehouse_id,source_domain,source_entity_type,source_entity_id,actor_user_id)
        values(s.id,s.status,'AVAILABLE',s.current_warehouse_id,s.current_warehouse_id,'SALES','FULFILLMENT',p_fulfillment_id,v_actor);
      end if;
    end if;
  end loop;
  select not exists(select 1 from inventory.reservation_lines where reservation_id=r.id and consumed_qty<quantity) into v_all_consumed;
  if v_all_consumed then
    update inventory.reservations set status='CONSUMED',consumed_at=now(),updated_at=now(),updated_by=v_actor,version_no=version_no+1 where id=r.id;
    perform inventory.emit_event('inventory.reservation.consumed.v1','RESERVATION',r.id,null,r.business_unit_id,p_idempotency_key,jsonb_build_object('reservation_id',r.id,'fulfillment_id',p_fulfillment_id));
  else
    update inventory.reservations set updated_at=now(),updated_by=v_actor,version_no=version_no+1 where id=r.id;
  end if;
  perform audit.write_event('CONSUME_RESERVATION_FOR_FULFILLMENT','INVENTORY','RESERVATION',r.id,null,jsonb_build_object('fulfillment_id',p_fulfillment_id,'fully_consumed',v_all_consumed),null,'INFO');
  return r.id;
end $$;

revoke all on function inventory.consume_reservation_for_fulfillment(uuid,uuid,jsonb,text) from public,anon,authenticated;
grant execute on function inventory.consume_reservation_for_fulfillment(uuid,uuid,jsonb,text) to app_api;
