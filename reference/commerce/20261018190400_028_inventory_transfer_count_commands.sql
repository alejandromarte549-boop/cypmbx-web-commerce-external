-- CYPMBX FASE 4 — Inventory transfer + stock count commands

create or replace function inventory.create_transfer_order(
  p_business_unit_id uuid,p_transfer_number text,p_source_warehouse_id uuid,p_destination_warehouse_id uuid,
  p_idempotency_key text,p_lines jsonb
)
returns uuid
language plpgsql
security definer
set search_path=''
as $$
declare v_actor uuid:=iam.current_actor_user_id(); v_id uuid:=gen_random_uuid(); v_line jsonb; v_no int:=0; v_product uuid; v_lot uuid; v_qty numeric(20,6);
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('INVENTORY.MOVE',null,p_business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if p_source_warehouse_id=p_destination_warehouse_id then raise exception 'VALIDATION_ERROR: warehouses'; end if;
  if not exists(select 1 from inventory.warehouses where id=p_source_warehouse_id and business_unit_id=p_business_unit_id and status='ACTIVE')
     or not exists(select 1 from inventory.warehouses where id=p_destination_warehouse_id and business_unit_id=p_business_unit_id and status='ACTIVE') then
    raise exception 'INVENTORY_WAREHOUSE_INVALID';
  end if;
  if jsonb_typeof(p_lines)<>'array' or jsonb_array_length(p_lines)=0 then raise exception 'VALIDATION_ERROR: lines'; end if;
  insert into inventory.transfer_orders(id,business_unit_id,transfer_number,source_warehouse_id,destination_warehouse_id,status,idempotency_key,created_by)
  values(v_id,p_business_unit_id,p_transfer_number,p_source_warehouse_id,p_destination_warehouse_id,'DRAFT',p_idempotency_key,v_actor)
  on conflict(business_unit_id,idempotency_key) do nothing;
  if not found then select id into v_id from inventory.transfer_orders where business_unit_id=p_business_unit_id and idempotency_key=p_idempotency_key; return v_id; end if;
  for v_line in select value from jsonb_array_elements(p_lines) loop
    v_no:=v_no+1; v_product:=(v_line->>'product_id')::uuid; v_lot:=nullif(v_line->>'lot_id','')::uuid; v_qty:=(v_line->>'requested_qty')::numeric;
    perform inventory.require_physical_product(v_product,null,v_lot);
    if v_qty<=0 then raise exception 'VALIDATION_ERROR: quantity'; end if;
    insert into inventory.transfer_order_lines(transfer_order_id,line_no,product_id,lot_id,requested_qty)
    values(v_id,coalesce((v_line->>'line_no')::int,v_no),v_product,v_lot,v_qty);
  end loop;
  perform audit.write_event('CREATE_TRANSFER','INVENTORY','TRANSFER_ORDER',v_id,null,jsonb_build_object('status','DRAFT'),null,'INFO');
  return v_id;
end $$;

create or replace function inventory.transition_transfer_order(p_transfer_id uuid,p_action text,p_expected_version_no bigint,p_reason text default null)
returns bigint
language plpgsql
security definer
set search_path=''
as $$
declare r inventory.transfer_orders%rowtype; l inventory.transfer_order_lines%rowtype; v_actor uuid:=iam.current_actor_user_id(); v_to text; v_event text; v_lines jsonb; v_move uuid;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into r from inventory.transfer_orders where id=p_transfer_id for update;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  if r.version_no<>p_expected_version_no then raise exception 'CONCURRENCY_CONFLICT'; end if;
  if not iam.has_permission('INVENTORY.MOVE',null,r.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;

  if p_action='REQUEST' and r.status='DRAFT' then v_to:='REQUESTED'; v_event:='inventory.transfer.requested.v1';
  elsif p_action='APPROVE' and r.status='REQUESTED' then v_to:='APPROVED'; v_event:='inventory.transfer.approved.v1';
  elsif p_action='DISPATCH' and r.status='APPROVED' then v_to:='IN_TRANSIT'; v_event:='inventory.transfer.dispatched.v1';
  elsif p_action='RECEIVE' and r.status='IN_TRANSIT' then v_to:='RECEIVED'; v_event:='inventory.transfer.received.v1';
  elsif p_action='CANCEL' and r.status in ('DRAFT','REQUESTED','APPROVED') then v_to:='CANCELLED'; v_event:='inventory.transfer.cancelled.v1';
  else raise exception 'INVALID_STATE_TRANSITION'; end if;

  if p_action='DISPATCH' then
    select jsonb_agg(jsonb_build_object('line_no',line_no,'product_id',product_id,'warehouse_id',r.source_warehouse_id,'lot_id',lot_id,'quantity_delta',-requested_qty) order by line_no)
    into v_lines from inventory.transfer_order_lines where transfer_order_id=r.id;
    v_move:=inventory.post_movement((select legal_entity_id from inventory.warehouses where id=r.source_warehouse_id),r.business_unit_id,'TRANSFER_OUT',r.transfer_number||'-OUT','INVENTORY','TRANSFER_ORDER',r.id,r.idempotency_key||':dispatch',v_lines,p_reason,null);
    update inventory.transfer_order_lines set dispatched_qty=requested_qty where transfer_order_id=r.id;
  elsif p_action='RECEIVE' then
    select jsonb_agg(jsonb_build_object('line_no',line_no,'product_id',product_id,'warehouse_id',r.destination_warehouse_id,'lot_id',lot_id,'quantity_delta',dispatched_qty) order by line_no)
    into v_lines from inventory.transfer_order_lines where transfer_order_id=r.id;
    v_move:=inventory.post_movement((select legal_entity_id from inventory.warehouses where id=r.destination_warehouse_id),r.business_unit_id,'TRANSFER_IN',r.transfer_number||'-IN','INVENTORY','TRANSFER_ORDER',r.id,r.idempotency_key||':receive',v_lines,p_reason,null);
    update inventory.transfer_order_lines set received_qty=dispatched_qty where transfer_order_id=r.id;
  end if;

  update inventory.transfer_orders set status=v_to,
    requested_at=case when v_to='REQUESTED' then now() else requested_at end,
    requested_by=case when v_to='REQUESTED' then v_actor else requested_by end,
    approved_at=case when v_to='APPROVED' then now() else approved_at end,
    approved_by=case when v_to='APPROVED' then v_actor else approved_by end,
    dispatched_at=case when v_to='IN_TRANSIT' then now() else dispatched_at end,
    received_at=case when v_to='RECEIVED' then now() else received_at end,
    updated_at=now(),updated_by=v_actor,version_no=version_no+1
  where id=r.id;
  perform audit.write_event(p_action||'_TRANSFER','INVENTORY','TRANSFER_ORDER',r.id,jsonb_build_object('status',r.status),jsonb_build_object('status',v_to),p_reason,'INFO');
  perform inventory.emit_event(v_event,'TRANSFER_ORDER',r.id,null,r.business_unit_id,r.idempotency_key,jsonb_build_object('transfer_order_id',r.id,'status',v_to,'movement_id',v_move));
  return r.version_no+1;
end $$;

create or replace function inventory.create_stock_count(p_warehouse_id uuid,p_count_number text,p_product_ids uuid[] default null)
returns uuid
language plpgsql
security definer
set search_path=''
as $$
declare v_actor uuid:=iam.current_actor_user_id(); v_id uuid:=gen_random_uuid(); w inventory.warehouses%rowtype;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into w from inventory.warehouses where id=p_warehouse_id and status='ACTIVE';
  if w.id is null then raise exception 'INVENTORY_WAREHOUSE_INVALID'; end if;
  if not iam.has_permission('INVENTORY.MOVE',w.legal_entity_id,w.business_unit_id,w.location_id) then raise exception 'PERMISSION_DENIED'; end if;
  insert into inventory.stock_counts(id,warehouse_id,count_number,status,created_by) values(v_id,p_warehouse_id,p_count_number,'DRAFT',v_actor);
  insert into inventory.stock_count_lines(stock_count_id,line_no,product_id,expected_qty)
  select v_id,row_number() over(order by b.product_id)::int,b.product_id,b.on_hand_qty
  from inventory.stock_balances b
  where b.warehouse_id=p_warehouse_id and (p_product_ids is null or b.product_id=any(p_product_ids));
  perform audit.write_event('CREATE_STOCK_COUNT','INVENTORY','STOCK_COUNT',v_id,null,jsonb_build_object('status','DRAFT','warehouse_id',p_warehouse_id),null,'INFO');
  return v_id;
end $$;

create or replace function inventory.record_stock_count_line(p_stock_count_id uuid,p_product_id uuid,p_counted_qty numeric,p_expected_version_no bigint,p_reason text default null)
returns bigint
language plpgsql
security definer
set search_path=''
as $$
declare r inventory.stock_counts%rowtype; w inventory.warehouses%rowtype; v_actor uuid:=iam.current_actor_user_id();
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into r from inventory.stock_counts where id=p_stock_count_id for update;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  if r.version_no<>p_expected_version_no then raise exception 'CONCURRENCY_CONFLICT'; end if;
  if r.status not in ('DRAFT','IN_PROGRESS') or p_counted_qty<0 then raise exception 'INVALID_STATE_TRANSITION'; end if;
  select * into w from inventory.warehouses where id=r.warehouse_id;
  if not iam.has_permission('INVENTORY.MOVE',w.legal_entity_id,w.business_unit_id,w.location_id) then raise exception 'PERMISSION_DENIED'; end if;
  update inventory.stock_count_lines set counted_qty=p_counted_qty,reason=coalesce(p_reason,reason) where stock_count_id=r.id and product_id=p_product_id and lot_id is null and serial_id is null;
  if not found then
    insert into inventory.stock_count_lines(stock_count_id,line_no,product_id,expected_qty,counted_qty,reason)
    select r.id,coalesce(max(line_no),0)+1,p_product_id,coalesce((select on_hand_qty from inventory.stock_balances where warehouse_id=r.warehouse_id and product_id=p_product_id),0),p_counted_qty,p_reason from inventory.stock_count_lines where stock_count_id=r.id;
  end if;
  update inventory.stock_counts set status='IN_PROGRESS',started_at=coalesce(started_at,now()),version_no=version_no+1 where id=r.id;
  return r.version_no+1;
end $$;

create or replace function inventory.transition_stock_count(p_stock_count_id uuid,p_action text,p_expected_version_no bigint,p_reason text default null)
returns bigint
language plpgsql
security definer
set search_path=''
as $$
declare r inventory.stock_counts%rowtype; w inventory.warehouses%rowtype; v_actor uuid:=iam.current_actor_user_id(); v_to text; v_lines jsonb; v_move uuid;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into r from inventory.stock_counts where id=p_stock_count_id for update;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  if r.version_no<>p_expected_version_no then raise exception 'CONCURRENCY_CONFLICT'; end if;
  select * into w from inventory.warehouses where id=r.warehouse_id;
  if not iam.has_permission('INVENTORY.MOVE',w.legal_entity_id,w.business_unit_id,w.location_id) then raise exception 'PERMISSION_DENIED'; end if;

  if p_action='START' and r.status='DRAFT' then v_to:='IN_PROGRESS';
  elsif p_action='REVIEW' and r.status='IN_PROGRESS' then
    if exists(select 1 from inventory.stock_count_lines where stock_count_id=r.id and counted_qty is null) then raise exception 'STOCK_COUNT_INCOMPLETE'; end if;
    v_to:='REVIEW';
  elsif p_action='POST' and r.status='REVIEW' then v_to:='POSTED';
  elsif p_action='CANCEL' and r.status in ('DRAFT','IN_PROGRESS','REVIEW') then v_to:='CANCELLED';
  else raise exception 'INVALID_STATE_TRANSITION'; end if;

  if p_action='POST' then
    select jsonb_agg(jsonb_build_object('line_no',line_no,'product_id',product_id,'warehouse_id',r.warehouse_id,'lot_id',lot_id,'serial_id',serial_id,'quantity_delta',variance_qty) order by line_no)
    into v_lines from inventory.stock_count_lines where stock_count_id=r.id and variance_qty<>0;
    if v_lines is not null then
      v_move:=inventory.post_movement(w.legal_entity_id,w.business_unit_id,'ADJUSTMENT_POSITIVE',r.count_number||'-ADJ','INVENTORY','STOCK_COUNT',r.id,r.id::text||':post',v_lines,p_reason,null);
    end if;
  end if;

  update inventory.stock_counts set status=v_to,
    started_at=case when v_to='IN_PROGRESS' then coalesce(started_at,now()) else started_at end,
    review_at=case when v_to='REVIEW' then now() else review_at end,
    posted_at=case when v_to='POSTED' then now() else posted_at end,
    posted_by=case when v_to='POSTED' then v_actor else posted_by end,
    adjustment_movement_id=case when v_to='POSTED' then v_move else adjustment_movement_id end,
    version_no=version_no+1 where id=r.id;
  perform audit.write_event(p_action||'_STOCK_COUNT','INVENTORY','STOCK_COUNT',r.id,jsonb_build_object('status',r.status),jsonb_build_object('status',v_to,'adjustment_movement_id',v_move),p_reason,'INFO');
  return r.version_no+1;
end $$;

revoke execute on function inventory.create_transfer_order(uuid,text,uuid,uuid,text,jsonb) from public,anon,authenticated;
revoke execute on function inventory.transition_transfer_order(uuid,text,bigint,text) from public,anon,authenticated;
revoke execute on function inventory.create_stock_count(uuid,text,uuid[]) from public,anon,authenticated;
revoke execute on function inventory.record_stock_count_line(uuid,uuid,numeric,bigint,text) from public,anon,authenticated;
revoke execute on function inventory.transition_stock_count(uuid,text,bigint,text) from public,anon,authenticated;
grant execute on function inventory.create_transfer_order(uuid,text,uuid,uuid,text,jsonb) to app_api;
grant execute on function inventory.transition_transfer_order(uuid,text,bigint,text) to app_api;
grant execute on function inventory.create_stock_count(uuid,text,uuid[]) to app_api;
grant execute on function inventory.record_stock_count_line(uuid,uuid,numeric,bigint,text) to app_api;
grant execute on function inventory.transition_stock_count(uuid,text,bigint,text) to app_api;
