-- CYPMBX FASE 4 — Sales Fulfillment lifecycle and physical dispatch

create or replace function sales.guard_fulfillment_transition()
returns trigger language plpgsql set search_path=''
as $$ begin
  if new.status=old.status then return new; end if;
  if old.status='REQUESTED' and new.status not in ('RESERVED','CANCELLED') then raise exception 'FULFILLMENT_INVALID_STATE'; end if;
  if old.status='RESERVED' and new.status not in ('READY','CANCELLED') then raise exception 'FULFILLMENT_INVALID_STATE'; end if;
  if old.status='READY' and new.status not in ('DISPATCHED','CANCELLED') then raise exception 'FULFILLMENT_INVALID_STATE'; end if;
  if old.status='DISPATCHED' and new.status<>'COMPLETED' then raise exception 'FULFILLMENT_INVALID_STATE'; end if;
  if old.status in ('COMPLETED','CANCELLED') then raise exception 'FULFILLMENT_INVALID_STATE'; end if;
  return new;
end $$;
create trigger fulfillment_transition_guard before update of status on sales.fulfillments for each row execute function sales.guard_fulfillment_transition();

create or replace function sales.request_fulfillment(
  p_sales_order_id uuid,p_fulfillment_number text,p_fulfillment_type text,p_warehouse_id uuid,p_lines jsonb,p_idempotency_key text
) returns uuid language plpgsql security definer set search_path=''
as $$
declare
  o sales.sales_orders%rowtype; l sales.sales_order_lines%rowtype; x jsonb; v_actor uuid:=iam.current_actor_user_id(); v_id uuid:=gen_random_uuid();
  v_order_line uuid; v_qty numeric; v_existing numeric; v_res_line uuid; rl inventory.reservation_lines%rowtype; v_wh uuid;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into o from sales.sales_orders where id=p_sales_order_id for update;
  if o.id is null then raise exception 'NOT_FOUND'; end if;
  if o.status not in ('CONFIRMED','FULFILLING') then raise exception 'SALES_ORDER_INVALID_STATE'; end if;
  if not iam.has_permission('SALES.FULFILLMENT.MANAGE',o.legal_entity_id,o.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if p_fulfillment_type not in ('PICKUP','INTERNAL_DELIVERY','MBX','EXTERNAL_CARRIER') or nullif(btrim(coalesce(p_fulfillment_number,'')),'') is null or nullif(btrim(coalesce(p_idempotency_key,'')),'') is null then raise exception 'VALIDATION_ERROR'; end if;
  if jsonb_typeof(p_lines)<>'array' or jsonb_array_length(p_lines)=0 then raise exception 'VALIDATION_ERROR: lines'; end if;
  select id into v_id from sales.fulfillments where sales_order_id=o.id and idempotency_key=p_idempotency_key;
  if v_id is not null then return v_id; end if;
  v_id:=gen_random_uuid();
  insert into sales.fulfillments(id,sales_order_id,fulfillment_number,fulfillment_type,status,warehouse_id,idempotency_key,created_by,updated_by)
  values(v_id,o.id,p_fulfillment_number,p_fulfillment_type,'REQUESTED',p_warehouse_id,p_idempotency_key,v_actor,v_actor);
  for x in select value from jsonb_array_elements(p_lines) loop
    v_order_line:=(x->>'sales_order_line_id')::uuid; v_qty:=(x->>'quantity')::numeric; v_res_line:=nullif(x->>'reservation_line_id','')::uuid; v_wh:=nullif(x->>'warehouse_id','')::uuid;
    if v_qty<=0 then raise exception 'VALIDATION_ERROR: quantity'; end if;
    select * into l from sales.sales_order_lines where id=v_order_line and sales_order_id=o.id;
    if l.id is null or l.line_type<>'PRODUCT' or l.product_id is null then raise exception 'VALIDATION_ERROR: sales_order_line'; end if;
    if v_wh is null then v_wh:=coalesce(p_warehouse_id,l.warehouse_id); end if;
    if v_wh is null then raise exception 'VALIDATION_ERROR: warehouse'; end if;
    select coalesce(sum(fl.quantity),0) into v_existing
      from sales.fulfillment_lines fl join sales.fulfillments f on f.id=fl.fulfillment_id
      where f.sales_order_id=o.id and fl.sales_order_line_id=l.id and f.status<>'CANCELLED';
    if v_existing+v_qty>l.quantity then raise exception 'FULFILLMENT_EXCEEDS_ORDER_QTY'; end if;
    if o.inventory_reservation_id is not null then
      if v_res_line is null then raise exception 'VALIDATION_ERROR: reservation_line_id'; end if;
      select * into rl from inventory.reservation_lines where id=v_res_line and reservation_id=o.inventory_reservation_id;
      if rl.id is null or rl.product_id<>l.product_id or rl.warehouse_id<>v_wh or rl.quantity-rl.consumed_qty<v_qty then raise exception 'FULFILLMENT_EXCEEDS_ORDER_QTY'; end if;
    end if;
    insert into sales.fulfillment_lines(fulfillment_id,sales_order_line_id,product_id,warehouse_id,quantity,reservation_line_id,serial_id,lot_id,status,created_by)
    values(v_id,l.id,l.product_id,v_wh,v_qty,v_res_line,nullif(x->>'serial_id','')::uuid,nullif(x->>'lot_id','')::uuid,'PENDING',v_actor);
  end loop;
  if o.status='CONFIRMED' then update sales.sales_orders set status='FULFILLING',updated_at=now(),updated_by=v_actor,version_no=version_no+1 where id=o.id; end if;
  perform audit.write_event('REQUEST_FULFILLMENT','SALES','FULFILLMENT',v_id,null,jsonb_build_object('sales_order_id',o.id,'fulfillment_type',p_fulfillment_type),null,'INFO');
  perform sales.emit_event('sales.fulfillment.requested.v1','FULFILLMENT',v_id,o.business_unit_id,p_idempotency_key,jsonb_build_object('fulfillment_id',v_id,'sales_order_id',o.id,'type',p_fulfillment_type));
  return v_id;
end $$;

create or replace function sales.reserve_fulfillment(p_fulfillment_id uuid)
returns uuid language plpgsql security definer set search_path=''
as $$
declare f sales.fulfillments%rowtype; o sales.sales_orders%rowtype; r inventory.reservations%rowtype; v_actor uuid:=iam.current_actor_user_id(); begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into f from sales.fulfillments where id=p_fulfillment_id for update;
  if f.id is null then raise exception 'NOT_FOUND'; end if;
  select * into o from sales.sales_orders where id=f.sales_order_id;
  if not iam.has_permission('SALES.FULFILLMENT.MANAGE',o.legal_entity_id,o.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if f.status='RESERVED' then return f.id; end if;
  if f.status<>'REQUESTED' then raise exception 'FULFILLMENT_INVALID_STATE'; end if;
  if o.inventory_reservation_id is not null then
    select * into r from inventory.reservations where id=o.inventory_reservation_id;
    if r.id is null or r.status<>'ACTIVE' then raise exception 'RESERVATION_EXPIRED'; end if;
  end if;
  update sales.fulfillments set status='RESERVED',updated_at=now(),updated_by=v_actor where id=f.id;
  update sales.fulfillment_lines set status='RESERVED' where fulfillment_id=f.id;
  perform audit.write_event('RESERVE_FULFILLMENT','SALES','FULFILLMENT',f.id,jsonb_build_object('status','REQUESTED'),jsonb_build_object('status','RESERVED'),null,'INFO');
  return f.id;
end $$;

create or replace function sales.mark_fulfillment_ready(p_fulfillment_id uuid)
returns uuid language plpgsql security definer set search_path=''
as $$
declare f sales.fulfillments%rowtype; o sales.sales_orders%rowtype; v_actor uuid:=iam.current_actor_user_id(); begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into f from sales.fulfillments where id=p_fulfillment_id for update;
  if f.id is null then raise exception 'NOT_FOUND'; end if;
  select * into o from sales.sales_orders where id=f.sales_order_id;
  if not iam.has_permission('SALES.FULFILLMENT.MANAGE',o.legal_entity_id,o.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if f.status='READY' then return f.id; end if;
  if f.status<>'RESERVED' then raise exception 'FULFILLMENT_INVALID_STATE'; end if;
  update sales.fulfillments set status='READY',ready_at=now(),updated_at=now(),updated_by=v_actor where id=f.id;
  update sales.fulfillment_lines set status='READY' where fulfillment_id=f.id;
  perform audit.write_event('READY_FULFILLMENT','SALES','FULFILLMENT',f.id,jsonb_build_object('status','RESERVED'),jsonb_build_object('status','READY'),null,'INFO');
  perform sales.emit_event('sales.fulfillment.ready.v1','FULFILLMENT',f.id,o.business_unit_id,null,jsonb_build_object('fulfillment_id',f.id,'sales_order_id',o.id));
  return f.id;
end $$;

create or replace function sales.dispatch_fulfillment(p_fulfillment_id uuid,p_idempotency_key text)
returns uuid language plpgsql security definer set search_path=''
as $$
declare
  f sales.fulfillments%rowtype; o sales.sales_orders%rowtype; v_actor uuid:=iam.current_actor_user_id(); v_consume jsonb; v_move_lines jsonb; v_movement uuid; idem events.idempotency_keys%rowtype; v_hash text;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if nullif(btrim(coalesce(p_idempotency_key,'')),'') is null then raise exception 'IDEMPOTENCY_KEY_REQUIRED'; end if;
  select * into f from sales.fulfillments where id=p_fulfillment_id for update;
  if f.id is null then raise exception 'NOT_FOUND'; end if;
  select * into o from sales.sales_orders where id=f.sales_order_id;
  if not iam.has_permission('SALES.FULFILLMENT.DISPATCH',o.legal_entity_id,o.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  v_hash:=encode(extensions.digest(convert_to(jsonb_build_object('fulfillment_id',f.id)::text,'UTF8'),'sha256'),'hex');
  select * into idem from events.idempotency_keys where scope='sales:dispatch_fulfillment:'||o.business_unit_id::text and idempotency_key=p_idempotency_key for update;
  if idem.id is not null then if idem.request_hash<>v_hash then raise exception 'IDEMPOTENCY_CONFLICT'; end if; return f.id; end if;
  if f.status<>'READY' then raise exception 'FULFILLMENT_INVALID_STATE'; end if;
  insert into events.idempotency_keys(scope,idempotency_key,request_hash,state,actor_user_id,request_id)
  values('sales:dispatch_fulfillment:'||o.business_unit_id::text,p_idempotency_key,v_hash,'IN_PROGRESS',v_actor,iam.current_request_id());
  select jsonb_agg(jsonb_build_object('reservation_line_id',fl.reservation_line_id,'quantity',fl.quantity) order by fl.id)
    into v_consume from sales.fulfillment_lines fl where fl.fulfillment_id=f.id and fl.reservation_line_id is not null;
  if o.inventory_reservation_id is not null and v_consume is not null then
    perform inventory.consume_reservation_for_fulfillment(o.inventory_reservation_id,f.id,v_consume,'sales:fulfillment:consume:'||p_idempotency_key);
  end if;
  select jsonb_agg(jsonb_build_object('line_no',z.rn,'product_id',z.product_id,'warehouse_id',z.warehouse_id,'lot_id',z.lot_id,'serial_id',z.serial_id,'quantity_delta',-z.quantity,'unit_cost_snapshot',z.cost_snapshot,'currency_code',o.currency_code,'metadata',jsonb_build_object('fulfillment_id',f.id,'sales_order_line_id',z.sales_order_line_id)) order by z.rn)
    into v_move_lines
  from (
    select row_number() over(order by fl.id) rn,fl.product_id,fl.warehouse_id,fl.lot_id,fl.serial_id,fl.quantity,fl.sales_order_line_id,sol.cost_snapshot
    from sales.fulfillment_lines fl join sales.sales_order_lines sol on sol.id=fl.sales_order_line_id where fl.fulfillment_id=f.id
  ) z;
  v_movement:=inventory.post_movement(o.legal_entity_id,o.business_unit_id,'SALE_OUT','SALE-'||f.fulfillment_number,'SALES','FULFILLMENT',f.id,'sales:fulfillment:movement:'||p_idempotency_key,v_move_lines,null,null);
  update sales.fulfillments set status='DISPATCHED',confirmed_at=now(),confirmed_by=v_actor,inventory_movement_id=v_movement,updated_at=now(),updated_by=v_actor where id=f.id;
  update sales.fulfillment_lines set status='DISPATCHED' where fulfillment_id=f.id;
  perform audit.write_event('DISPATCH_FULFILLMENT','SALES','FULFILLMENT',f.id,jsonb_build_object('status','READY'),jsonb_build_object('status','DISPATCHED','inventory_movement_id',v_movement),null,'INFO');
  perform sales.emit_event('sales.fulfillment.dispatched.v1','FULFILLMENT',f.id,o.business_unit_id,p_idempotency_key,jsonb_build_object('fulfillment_id',f.id,'sales_order_id',o.id,'inventory_movement_id',v_movement));
  update events.idempotency_keys set state='COMPLETED',response_status=200,response_ref=f.id::text,response_body=jsonb_build_object('fulfillment_id',f.id,'inventory_movement_id',v_movement),completed_at=now() where scope='sales:dispatch_fulfillment:'||o.business_unit_id::text and idempotency_key=p_idempotency_key;
  return f.id;
end $$;

create or replace function sales.complete_fulfillment(p_fulfillment_id uuid,p_idempotency_key text)
returns uuid language plpgsql security definer set search_path=''
as $$
declare f sales.fulfillments%rowtype; o sales.sales_orders%rowtype; v_actor uuid:=iam.current_actor_user_id(); idem events.idempotency_keys%rowtype; v_hash text; v_all_done boolean; begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if nullif(btrim(coalesce(p_idempotency_key,'')),'') is null then raise exception 'IDEMPOTENCY_KEY_REQUIRED'; end if;
  select * into f from sales.fulfillments where id=p_fulfillment_id for update;
  if f.id is null then raise exception 'NOT_FOUND'; end if;
  select * into o from sales.sales_orders where id=f.sales_order_id for update;
  if not iam.has_permission('SALES.FULFILLMENT.MANAGE',o.legal_entity_id,o.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  v_hash:=encode(extensions.digest(convert_to(jsonb_build_object('fulfillment_id',f.id)::text,'UTF8'),'sha256'),'hex');
  select * into idem from events.idempotency_keys where scope='sales:complete_fulfillment:'||o.business_unit_id::text and idempotency_key=p_idempotency_key for update;
  if idem.id is not null then if idem.request_hash<>v_hash then raise exception 'IDEMPOTENCY_CONFLICT'; end if; return f.id; end if;
  if f.status<>'DISPATCHED' then raise exception 'FULFILLMENT_INVALID_STATE'; end if;
  insert into events.idempotency_keys(scope,idempotency_key,request_hash,state,actor_user_id,request_id)
  values('sales:complete_fulfillment:'||o.business_unit_id::text,p_idempotency_key,v_hash,'IN_PROGRESS',v_actor,iam.current_request_id());
  update sales.fulfillments set status='COMPLETED',updated_at=now(),updated_by=v_actor where id=f.id;
  update sales.fulfillment_lines set status='COMPLETED' where fulfillment_id=f.id;
  update sales.sales_order_lines sol set fulfillment_status='COMPLETED'
  where sol.sales_order_id=o.id and sol.line_type='PRODUCT' and coalesce((select sum(fl.quantity) from sales.fulfillment_lines fl join sales.fulfillments fx on fx.id=fl.fulfillment_id where fl.sales_order_line_id=sol.id and fx.status='COMPLETED'),0)>=sol.quantity;
  select not exists(select 1 from sales.sales_order_lines where sales_order_id=o.id and line_type='PRODUCT' and fulfillment_status<>'COMPLETED') into v_all_done;
  if v_all_done and o.status='FULFILLING' then
    update sales.sales_orders set status='COMPLETED',updated_at=now(),updated_by=v_actor,version_no=version_no+1 where id=o.id;
    perform sales.emit_event('sales.order.completed.v1','SALES_ORDER',o.id,o.business_unit_id,p_idempotency_key,jsonb_build_object('sales_order_id',o.id));
  end if;
  perform audit.write_event('COMPLETE_FULFILLMENT','SALES','FULFILLMENT',f.id,jsonb_build_object('status','DISPATCHED'),jsonb_build_object('status','COMPLETED'),null,'INFO');
  perform sales.emit_event('sales.fulfillment.completed.v1','FULFILLMENT',f.id,o.business_unit_id,p_idempotency_key,jsonb_build_object('fulfillment_id',f.id,'sales_order_id',o.id));
  update events.idempotency_keys set state='COMPLETED',response_status=200,response_ref=f.id::text,response_body=jsonb_build_object('fulfillment_id',f.id,'order_completed',v_all_done),completed_at=now() where scope='sales:complete_fulfillment:'||o.business_unit_id::text and idempotency_key=p_idempotency_key;
  return f.id;
end $$;

create or replace function sales.cancel_fulfillment(p_fulfillment_id uuid,p_reason text)
returns uuid language plpgsql security definer set search_path=''
as $$
declare f sales.fulfillments%rowtype; o sales.sales_orders%rowtype; v_actor uuid:=iam.current_actor_user_id(); begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into f from sales.fulfillments where id=p_fulfillment_id for update;
  if f.id is null then raise exception 'NOT_FOUND'; end if;
  select * into o from sales.sales_orders where id=f.sales_order_id;
  if not iam.has_permission('SALES.FULFILLMENT.MANAGE',o.legal_entity_id,o.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if f.status='CANCELLED' then return f.id; end if;
  if f.status not in ('REQUESTED','RESERVED','READY') or nullif(btrim(coalesce(p_reason,'')),'') is null then raise exception 'FULFILLMENT_INVALID_STATE'; end if;
  update sales.fulfillments set status='CANCELLED',cancelled_at=now(),updated_at=now(),updated_by=v_actor where id=f.id;
  update sales.fulfillment_lines set status='CANCELLED' where fulfillment_id=f.id;
  perform audit.write_event('CANCEL_FULFILLMENT','SALES','FULFILLMENT',f.id,jsonb_build_object('status',f.status),jsonb_build_object('status','CANCELLED'),p_reason,'INFO');
  perform sales.emit_event('sales.fulfillment.cancelled.v1','FULFILLMENT',f.id,o.business_unit_id,null,jsonb_build_object('fulfillment_id',f.id,'sales_order_id',o.id));
  return f.id;
end $$;

revoke all on function sales.request_fulfillment(uuid,text,text,uuid,jsonb,text) from public,anon,authenticated;
revoke all on function sales.reserve_fulfillment(uuid) from public,anon,authenticated;
revoke all on function sales.mark_fulfillment_ready(uuid) from public,anon,authenticated;
revoke all on function sales.dispatch_fulfillment(uuid,text) from public,anon,authenticated;
revoke all on function sales.complete_fulfillment(uuid,text) from public,anon,authenticated;
revoke all on function sales.cancel_fulfillment(uuid,text) from public,anon,authenticated;
