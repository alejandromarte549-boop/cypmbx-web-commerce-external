-- CYPMBX FASE 4 — Procurement integrity + command surface

create or replace function procurement.emit_event(p_event_type text,p_aggregate_type text,p_aggregate_id uuid,p_legal_entity_id uuid,p_business_unit_id uuid,p_idempotency_key text,p_payload jsonb)
returns uuid language plpgsql security definer set search_path=''
as $$
declare v_id uuid:=gen_random_uuid(); begin
  insert into events.outbox(id,event_type,schema_version,aggregate_domain,aggregate_type,aggregate_id,legal_entity_id,business_unit_id,actor_user_id,request_id,correlation_id,idempotency_key,payload)
  values(v_id,p_event_type,1,'PROCUREMENT',p_aggregate_type,p_aggregate_id,p_legal_entity_id,p_business_unit_id,iam.current_actor_user_id(),iam.current_request_id(),iam.current_correlation_id(),p_idempotency_key,p_payload);
  return v_id;
end $$;
revoke execute on function procurement.emit_event(text,text,uuid,uuid,uuid,text,jsonb) from public,anon,authenticated;

create or replace function procurement.block_append_only()
returns trigger language plpgsql set search_path='' as $$ begin raise exception 'PROCUREMENT_IMMUTABLE'; end $$;
create trigger procurement_po_approvals_immutable before update or delete on procurement.purchase_order_approvals for each row execute function procurement.block_append_only();
create trigger procurement_warranty_events_immutable before update or delete on procurement.supplier_warranty_events for each row execute function procurement.block_append_only();
create trigger procurement_performance_immutable before update or delete on procurement.supplier_performance_snapshots for each row execute function procurement.block_append_only();
create trigger procurement_sourcing_allocations_immutable before update or delete on procurement.sourcing_allocations for each row execute function procurement.block_append_only();
create trigger procurement_sourcing_recalc_immutable before update or delete on procurement.sourcing_recalculation_passes for each row execute function procurement.block_append_only();

create or replace function procurement.guard_completed_sourcing_candidate()
returns trigger language plpgsql set search_path='' as $$
declare v_status text; begin
  select status into v_status from procurement.sourcing_runs where id=old.sourcing_run_id;
  if v_status='COMPLETED' then raise exception 'PROCUREMENT_SOURCING_IMMUTABLE'; end if;
  if tg_op='DELETE' then return old; end if; return new;
end $$;
create trigger procurement_sourcing_candidates_final_guard before update or delete on procurement.sourcing_candidates for each row execute function procurement.guard_completed_sourcing_candidate();

create or replace function procurement.guard_po_line_mutation()
returns trigger language plpgsql set search_path='' as $$
declare v_order uuid:=coalesce(new.purchase_order_id,old.purchase_order_id); v_status text; begin
  select status into v_status from procurement.purchase_orders where id=v_order;
  if v_status is distinct from 'DRAFT' then raise exception 'PROCUREMENT_ORDER_LINES_IMMUTABLE'; end if;
  if tg_op='DELETE' then return old; end if; return new;
end $$;
create trigger procurement_po_lines_state_guard before insert or update or delete on procurement.purchase_order_lines for each row execute function procurement.guard_po_line_mutation();

create or replace function procurement.create_purchase_order(
  p_legal_entity_id uuid,p_business_unit_id uuid,p_supplier_id uuid,p_destination_warehouse_id uuid,p_order_number text,p_order_date date,p_expected_date date,
  p_currency_code char(3),p_payment_mode text,p_idempotency_key text,p_lines jsonb,p_source_recommendation_id uuid default null
) returns uuid language plpgsql security definer set search_path=''
as $$
declare v_actor uuid:=iam.current_actor_user_id(); v_id uuid:=gen_random_uuid(); v_line jsonb; v_no int:=0; v_sub numeric(20,4):=0; v_disc numeric(20,4):=0; v_tax numeric(20,4):=0; v_qty numeric; v_cost numeric; v_ldisc numeric; v_ltax numeric; v_supplier procurement.suppliers%rowtype; begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('PROCUREMENT.ORDER',p_legal_entity_id,p_business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  select * into v_supplier from procurement.suppliers where id=p_supplier_id;
  if v_supplier.id is null or v_supplier.business_unit_id<>p_business_unit_id or v_supplier.status<>'ACTIVE' then raise exception 'PROCUREMENT_SUPPLIER_INVALID'; end if;
  if not exists(select 1 from inventory.warehouses w where w.id=p_destination_warehouse_id and w.business_unit_id=p_business_unit_id and w.legal_entity_id=p_legal_entity_id and w.status='ACTIVE' and w.allows_receipts) then raise exception 'PROCUREMENT_WAREHOUSE_INVALID'; end if;
  if jsonb_typeof(p_lines)<>'array' or jsonb_array_length(p_lines)=0 then raise exception 'VALIDATION_ERROR: lines'; end if;
  insert into procurement.purchase_orders(id,legal_entity_id,business_unit_id,supplier_id,destination_warehouse_id,order_number,order_date,expected_date,currency_code,payment_mode,status,payment_terms_snapshot,source_recommendation_id,idempotency_key,created_by)
  values(v_id,p_legal_entity_id,p_business_unit_id,p_supplier_id,p_destination_warehouse_id,p_order_number,p_order_date,p_expected_date,p_currency_code,p_payment_mode,'DRAFT',jsonb_build_object('payment_terms_days',v_supplier.payment_terms_days,'default_payment_mode',v_supplier.default_payment_mode),p_source_recommendation_id,p_idempotency_key,v_actor)
  on conflict(business_unit_id,idempotency_key) do nothing;
  if not found then select id into v_id from procurement.purchase_orders where business_unit_id=p_business_unit_id and idempotency_key=p_idempotency_key; return v_id; end if;
  for v_line in select value from jsonb_array_elements(p_lines) loop
    v_no:=v_no+1; v_qty:=(v_line->>'quantity_ordered')::numeric; v_cost:=(v_line->>'unit_cost')::numeric; v_ldisc:=coalesce((v_line->>'discount_amount')::numeric,0); v_ltax:=coalesce((v_line->>'tax_amount')::numeric,0);
    if v_qty<=0 or v_cost<0 or v_ldisc<0 or v_ltax<0 then raise exception 'VALIDATION_ERROR: line amounts'; end if;
    if not exists(select 1 from inventory.products p where p.id=(v_line->>'product_id')::uuid and p.business_unit_id=p_business_unit_id and p.status='ACTIVE') then raise exception 'PROCUREMENT_PRODUCT_INVALID'; end if;
    insert into procurement.purchase_order_lines(purchase_order_id,line_no,product_id,supplier_product_id,quantity_ordered,unit_cost,discount_amount,tax_amount,promised_lead_days,description_snapshot,metadata)
    values(v_id,coalesce((v_line->>'line_no')::int,v_no),(v_line->>'product_id')::uuid,nullif(v_line->>'supplier_product_id','')::uuid,v_qty,v_cost,v_ldisc,v_ltax,nullif(v_line->>'promised_lead_days','')::int,coalesce(nullif(v_line->>'description_snapshot',''),(select name from inventory.products where id=(v_line->>'product_id')::uuid)),coalesce(v_line->'metadata','{}'::jsonb));
    v_sub:=v_sub+(v_qty*v_cost); v_disc:=v_disc+v_ldisc; v_tax:=v_tax+v_ltax;
  end loop;
  update procurement.purchase_orders set subtotal=v_sub,discount_amount=v_disc,tax_amount=v_tax,total=v_sub-v_disc+v_tax where id=v_id;
  perform audit.write_event('CREATE_PURCHASE_ORDER','PROCUREMENT','PURCHASE_ORDER',v_id,null,jsonb_build_object('order_number',p_order_number,'total',v_sub-v_disc+v_tax),null,'INFO');
  perform procurement.emit_event('procurement.purchase_order.created.v1','PURCHASE_ORDER',v_id,p_legal_entity_id,p_business_unit_id,p_idempotency_key,jsonb_build_object('purchase_order_id',v_id,'total',v_sub-v_disc+v_tax));
  return v_id;
end $$;

create or replace function procurement.submit_purchase_order(p_purchase_order_id uuid)
returns uuid language plpgsql security definer set search_path=''
as $$
declare r procurement.purchase_orders%rowtype; v_actor uuid:=iam.current_actor_user_id(); begin
  select * into r from procurement.purchase_orders where id=p_purchase_order_id for update;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  if not iam.has_permission('PROCUREMENT.ORDER',r.legal_entity_id,r.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if r.status<>'DRAFT' then raise exception 'PROCUREMENT_ORDER_INVALID_STATE'; end if;
  if not exists(select 1 from procurement.purchase_order_lines where purchase_order_id=r.id) then raise exception 'VALIDATION_ERROR: lines'; end if;
  update procurement.purchase_orders set status='SUBMITTED',submitted_at=now(),submitted_by=v_actor,updated_at=now(),updated_by=v_actor,version_no=version_no+1 where id=r.id;
  perform audit.write_event('SUBMIT_PURCHASE_ORDER','PROCUREMENT','PURCHASE_ORDER',r.id,jsonb_build_object('status',r.status),jsonb_build_object('status','SUBMITTED'),null,'INFO');
  perform procurement.emit_event('procurement.purchase_order.submitted.v1','PURCHASE_ORDER',r.id,r.legal_entity_id,r.business_unit_id,r.idempotency_key||':submit',jsonb_build_object('purchase_order_id',r.id));
  return r.id;
end $$;

create or replace function procurement.approve_purchase_order(p_purchase_order_id uuid,p_reason text default null)
returns uuid language plpgsql security definer set search_path=''
as $$
declare r procurement.purchase_orders%rowtype; p procurement.approval_policies%rowtype; v_actor uuid:=iam.current_actor_user_id(); v_level int; v_count int; begin
  select * into r from procurement.purchase_orders where id=p_purchase_order_id for update;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  if r.status<>'SUBMITTED' then raise exception 'PROCUREMENT_ORDER_INVALID_STATE'; end if;
  select * into p from procurement.approval_policies where business_unit_id=r.business_unit_id and currency_code=r.currency_code and status='ACTIVE' and now()>=valid_from and (valid_to is null or now()<valid_to) and r.total>=min_amount and (max_amount is null or r.total<=max_amount) order by min_amount desc limit 1;
  if p.id is null then raise exception 'PROCUREMENT_APPROVAL_REQUIRED'; end if;
  if not iam.has_permission(p.required_permission_code,r.legal_entity_id,r.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if p.segregation_required and r.created_by=v_actor then raise exception 'PROCUREMENT_SOD_VIOLATION'; end if;
  select coalesce(max(approval_level),0)+1 into v_level from procurement.purchase_order_approvals where purchase_order_id=r.id and policy_id=p.id;
  insert into procurement.purchase_order_approvals(purchase_order_id,policy_id,approval_level,decision,decided_by,reason,snapshot_amount,currency_code)
  values(r.id,p.id,v_level,'APPROVED',v_actor,p_reason,r.total,r.currency_code);
  select count(*) into v_count from procurement.purchase_order_approvals where purchase_order_id=r.id and policy_id=p.id and decision='APPROVED';
  if v_count>=p.required_approvals then update procurement.purchase_orders set status='APPROVED',approved_at=now(),updated_at=now(),updated_by=v_actor,version_no=version_no+1 where id=r.id; end if;
  perform audit.write_event('APPROVE_PURCHASE_ORDER','PROCUREMENT','PURCHASE_ORDER',r.id,null,jsonb_build_object('approval_level',v_level,'completed',v_count>=p.required_approvals),p_reason,'INFO');
  perform procurement.emit_event('procurement.purchase_order.approved.v1','PURCHASE_ORDER',r.id,r.legal_entity_id,r.business_unit_id,r.idempotency_key||':approve:'||v_level,jsonb_build_object('purchase_order_id',r.id,'approval_level',v_level,'approval_complete',v_count>=p.required_approvals));
  return r.id;
end $$;

create or replace function procurement.reject_purchase_order(p_purchase_order_id uuid,p_reason text)
returns uuid language plpgsql security definer set search_path=''
as $$
declare r procurement.purchase_orders%rowtype; p procurement.approval_policies%rowtype; v_actor uuid:=iam.current_actor_user_id(); v_level int; begin
  select * into r from procurement.purchase_orders where id=p_purchase_order_id for update;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  if r.status<>'SUBMITTED' then raise exception 'PROCUREMENT_ORDER_INVALID_STATE'; end if;
  select * into p from procurement.approval_policies where business_unit_id=r.business_unit_id and currency_code=r.currency_code and status='ACTIVE' and now()>=valid_from and (valid_to is null or now()<valid_to) and r.total>=min_amount and (max_amount is null or r.total<=max_amount) order by min_amount desc limit 1;
  if p.id is null then raise exception 'PROCUREMENT_APPROVAL_REQUIRED'; end if;
  if not iam.has_permission(p.required_permission_code,r.legal_entity_id,r.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if p.segregation_required and r.created_by=v_actor then raise exception 'PROCUREMENT_SOD_VIOLATION'; end if;
  select coalesce(max(approval_level),0)+1 into v_level from procurement.purchase_order_approvals where purchase_order_id=r.id and policy_id=p.id;
  insert into procurement.purchase_order_approvals(purchase_order_id,policy_id,approval_level,decision,decided_by,reason,snapshot_amount,currency_code) values(r.id,p.id,v_level,'REJECTED',v_actor,p_reason,r.total,r.currency_code);
  perform audit.write_event('REJECT_PURCHASE_ORDER','PROCUREMENT','PURCHASE_ORDER',r.id,null,jsonb_build_object('approval_level',v_level),p_reason,'WARN');
  perform procurement.emit_event('procurement.purchase_order.rejected.v1','PURCHASE_ORDER',r.id,r.legal_entity_id,r.business_unit_id,r.idempotency_key||':reject:'||v_level,jsonb_build_object('purchase_order_id',r.id,'approval_level',v_level));
  return r.id;
end $$;

create or replace function procurement.cancel_purchase_order(p_purchase_order_id uuid,p_reason text)
returns uuid language plpgsql security definer set search_path=''
as $$
declare r procurement.purchase_orders%rowtype; v_actor uuid:=iam.current_actor_user_id(); begin
  select * into r from procurement.purchase_orders where id=p_purchase_order_id for update;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  if not iam.has_permission('PROCUREMENT.ORDER',r.legal_entity_id,r.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if r.status not in ('DRAFT','SUBMITTED','APPROVED') then raise exception 'PROCUREMENT_ORDER_INVALID_STATE'; end if;
  if r.status='APPROVED' and exists(select 1 from procurement.goods_receipts where purchase_order_id=r.id and status='CONFIRMED') then raise exception 'PROCUREMENT_ORDER_HAS_RECEIPT'; end if;
  update procurement.purchase_orders set status='CANCELLED',updated_at=now(),updated_by=v_actor,version_no=version_no+1 where id=r.id;
  perform audit.write_event('CANCEL_PURCHASE_ORDER','PROCUREMENT','PURCHASE_ORDER',r.id,jsonb_build_object('status',r.status),jsonb_build_object('status','CANCELLED'),p_reason,'WARN');
  perform procurement.emit_event('procurement.purchase_order.cancelled.v1','PURCHASE_ORDER',r.id,r.legal_entity_id,r.business_unit_id,r.idempotency_key||':cancel',jsonb_build_object('purchase_order_id',r.id,'reason',p_reason)); return r.id;
end $$;

create or replace function procurement.close_purchase_order(p_purchase_order_id uuid)
returns uuid language plpgsql security definer set search_path=''
as $$
declare r procurement.purchase_orders%rowtype; v_actor uuid:=iam.current_actor_user_id(); begin
  select * into r from procurement.purchase_orders where id=p_purchase_order_id for update;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  if not iam.has_permission('PROCUREMENT.ORDER',r.legal_entity_id,r.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if r.status<>'RECEIVED' then raise exception 'PROCUREMENT_ORDER_INVALID_STATE'; end if;
  update procurement.purchase_orders set status='CLOSED',closed_at=now(),updated_at=now(),updated_by=v_actor,version_no=version_no+1 where id=r.id;
  perform procurement.emit_event('procurement.purchase_order.closed.v1','PURCHASE_ORDER',r.id,r.legal_entity_id,r.business_unit_id,r.idempotency_key||':close',jsonb_build_object('purchase_order_id',r.id)); return r.id;
end $$;

create or replace function procurement.create_goods_receipt(p_purchase_order_id uuid,p_receipt_number text,p_idempotency_key text,p_lines jsonb,p_notes text default null)
returns uuid language plpgsql security definer set search_path=''
as $$
declare o procurement.purchase_orders%rowtype; v_actor uuid:=iam.current_actor_user_id(); v_id uuid:=gen_random_uuid(); v_line jsonb; v_no int:=0; pol procurement.purchase_order_lines%rowtype; v_prior numeric; v_qty numeric; begin
  select * into o from procurement.purchase_orders where id=p_purchase_order_id for update;
  if o.id is null then raise exception 'NOT_FOUND'; end if;
  if not iam.has_permission('PROCUREMENT.RECEIVE',o.legal_entity_id,o.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if o.status not in ('APPROVED','PARTIALLY_RECEIVED') then raise exception 'PROCUREMENT_ORDER_INVALID_STATE'; end if;
  if jsonb_typeof(p_lines)<>'array' or jsonb_array_length(p_lines)=0 then raise exception 'VALIDATION_ERROR: lines'; end if;
  insert into procurement.goods_receipts(id,purchase_order_id,warehouse_id,receipt_number,status,received_by,idempotency_key,notes,created_by)
  values(v_id,o.id,o.destination_warehouse_id,p_receipt_number,'DRAFT',v_actor,p_idempotency_key,p_notes,v_actor)
  on conflict(purchase_order_id,idempotency_key) do nothing;
  if not found then select id into v_id from procurement.goods_receipts where purchase_order_id=o.id and idempotency_key=p_idempotency_key; return v_id; end if;
  for v_line in select value from jsonb_array_elements(p_lines) loop
    v_no:=v_no+1; select * into pol from procurement.purchase_order_lines where id=(v_line->>'purchase_order_line_id')::uuid and purchase_order_id=o.id;
    if pol.id is null then raise exception 'GOODS_RECEIPT_INVALID_QUANTITY'; end if; v_qty:=(v_line->>'quantity_received')::numeric;
    select coalesce(sum(grl.quantity_received),0) into v_prior from procurement.goods_receipt_lines grl join procurement.goods_receipts gr on gr.id=grl.goods_receipt_id where gr.purchase_order_id=o.id and grl.purchase_order_line_id=pol.id and gr.status in ('DRAFT','CONFIRMED');
    if v_qty<=0 or v_prior+v_qty>pol.quantity_ordered then raise exception 'GOODS_RECEIPT_INVALID_QUANTITY'; end if;
    insert into procurement.goods_receipt_lines(goods_receipt_id,purchase_order_line_id,product_id,lot_id,quantity_received,unit_cost_snapshot,promised_lead_snapshot,actual_lead_days,line_no,metadata)
    values(v_id,pol.id,pol.product_id,nullif(v_line->>'lot_id','')::uuid,v_qty,pol.unit_cost,pol.promised_lead_days,nullif(v_line->>'actual_lead_days','')::int,coalesce((v_line->>'line_no')::int,v_no),coalesce(v_line->'metadata','{}'::jsonb));
  end loop; return v_id;
end $$;

create or replace function procurement.confirm_goods_receipt(p_goods_receipt_id uuid,p_movement_number text,p_idempotency_key text)
returns uuid language plpgsql security definer set search_path=''
as $$
declare gr procurement.goods_receipts%rowtype; o procurement.purchase_orders%rowtype; l record; p inventory.products%rowtype; v_actor uuid:=iam.current_actor_user_id(); v_lines jsonb:='[]'::jsonb; v_serial text; v_serial_id uuid; v_count int; v_move uuid; v_all_received boolean; begin
  select * into gr from procurement.goods_receipts where id=p_goods_receipt_id for update; if gr.id is null then raise exception 'NOT_FOUND'; end if;
  select * into o from procurement.purchase_orders where id=gr.purchase_order_id for update;
  if not iam.has_permission('PROCUREMENT.RECEIVE',o.legal_entity_id,o.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if gr.status<>'DRAFT' then if gr.status='CONFIRMED' then return gr.inventory_movement_id; end if; raise exception 'PROCUREMENT_RECEIPT_INVALID_STATE'; end if;
  for l in select grl.* from procurement.goods_receipt_lines grl where grl.goods_receipt_id=gr.id order by grl.line_no loop
    select * into p from inventory.products where id=l.product_id;
    if p.serialized then
      if jsonb_typeof(l.metadata->'serial_numbers')<>'array' or jsonb_array_length(l.metadata->'serial_numbers')<>l.quantity_received::int or l.quantity_received<>trunc(l.quantity_received) then raise exception 'GOODS_RECEIPT_SERIALS_REQUIRED'; end if;
      for v_serial in select jsonb_array_elements_text(l.metadata->'serial_numbers') loop
        v_serial_id:=gen_random_uuid();
        insert into inventory.serials(id,product_id,serial_number,lot_id,current_warehouse_id,status,origin_supplier_id,origin_receipt_line_id,origin_unit_cost,currency_code,created_by)
        values(v_serial_id,l.product_id,v_serial,l.lot_id,gr.warehouse_id,'AVAILABLE',o.supplier_id,l.id,l.unit_cost_snapshot,o.currency_code,v_actor);
        v_lines:=v_lines||jsonb_build_array(jsonb_build_object('product_id',l.product_id,'warehouse_id',gr.warehouse_id,'lot_id',l.lot_id,'serial_id',v_serial_id,'quantity_delta',1,'unit_cost_snapshot',l.unit_cost_snapshot,'currency_code',o.currency_code,'metadata',jsonb_build_object('goods_receipt_line_id',l.id)));
      end loop;
    else
      v_lines:=v_lines||jsonb_build_array(jsonb_build_object('product_id',l.product_id,'warehouse_id',gr.warehouse_id,'lot_id',l.lot_id,'quantity_delta',l.quantity_received,'unit_cost_snapshot',l.unit_cost_snapshot,'currency_code',o.currency_code,'metadata',jsonb_build_object('goods_receipt_line_id',l.id)));
    end if;
  end loop;
  v_move:=inventory.post_movement(o.legal_entity_id,o.business_unit_id,'RECEIPT_IN',p_movement_number,'PROCUREMENT','GOODS_RECEIPT',gr.id,p_idempotency_key,v_lines,'Goods receipt confirmed',null);
  update procurement.goods_receipts set status='CONFIRMED',confirmed_at=now(),confirmed_by=v_actor,inventory_movement_id=v_move,updated_at=now(),updated_by=v_actor,version_no=version_no+1 where id=gr.id;
  select bool_and(coalesce(x.received,0)>=pol.quantity_ordered) into v_all_received from procurement.purchase_order_lines pol left join (select grl.purchase_order_line_id,sum(grl.quantity_received) received from procurement.goods_receipt_lines grl join procurement.goods_receipts g on g.id=grl.goods_receipt_id where g.purchase_order_id=o.id and g.status='CONFIRMED' group by grl.purchase_order_line_id) x on x.purchase_order_line_id=pol.id where pol.purchase_order_id=o.id;
  update procurement.purchase_orders set status=case when v_all_received then 'RECEIVED' else 'PARTIALLY_RECEIVED' end,updated_at=now(),updated_by=v_actor,version_no=version_no+1 where id=o.id;
  perform audit.write_event('CONFIRM_GOODS_RECEIPT','PROCUREMENT','GOODS_RECEIPT',gr.id,jsonb_build_object('status','DRAFT'),jsonb_build_object('status','CONFIRMED','inventory_movement_id',v_move),null,'INFO');
  perform procurement.emit_event('procurement.goods_receipt.confirmed.v1','GOODS_RECEIPT',gr.id,o.legal_entity_id,o.business_unit_id,p_idempotency_key,jsonb_build_object('goods_receipt_id',gr.id,'purchase_order_id',o.id,'inventory_movement_id',v_move)); return v_move;
end $$;

create or replace function procurement.cancel_goods_receipt(p_goods_receipt_id uuid,p_reason text)
returns uuid language plpgsql security definer set search_path=''
as $$
declare gr procurement.goods_receipts%rowtype; o procurement.purchase_orders%rowtype; v_actor uuid:=iam.current_actor_user_id(); begin select * into gr from procurement.goods_receipts where id=p_goods_receipt_id for update; if gr.id is null then raise exception 'NOT_FOUND'; end if; select * into o from procurement.purchase_orders where id=gr.purchase_order_id; if not iam.has_permission('PROCUREMENT.RECEIVE',o.legal_entity_id,o.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if; if gr.status<>'DRAFT' then raise exception 'PROCUREMENT_RECEIPT_INVALID_STATE'; end if; update procurement.goods_receipts set status='CANCELLED',updated_at=now(),updated_by=v_actor,version_no=version_no+1,notes=concat_ws(E'\n',notes,p_reason) where id=gr.id; perform procurement.emit_event('procurement.goods_receipt.cancelled.v1','GOODS_RECEIPT',gr.id,o.legal_entity_id,o.business_unit_id,gr.idempotency_key||':cancel',jsonb_build_object('goods_receipt_id',gr.id,'reason',p_reason)); return gr.id; end $$;

create or replace function procurement.reverse_goods_receipt(p_goods_receipt_id uuid,p_reversal_number text,p_idempotency_key text,p_reason text)
returns uuid language plpgsql security definer set search_path=''
as $$
declare gr procurement.goods_receipts%rowtype; o procurement.purchase_orders%rowtype; v_actor uuid:=iam.current_actor_user_id(); v_rev uuid; begin select * into gr from procurement.goods_receipts where id=p_goods_receipt_id for update; if gr.id is null then raise exception 'NOT_FOUND'; end if; select * into o from procurement.purchase_orders where id=gr.purchase_order_id for update; if not iam.has_permission('PROCUREMENT.RECEIVE',o.legal_entity_id,o.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if; if gr.status<>'CONFIRMED' then raise exception 'PROCUREMENT_RECEIPT_INVALID_STATE'; end if; v_rev:=inventory.reverse_movement(gr.inventory_movement_id,p_reversal_number,p_idempotency_key,p_reason); update procurement.goods_receipts set status='REVERSED',updated_at=now(),updated_by=v_actor,version_no=version_no+1 where id=gr.id; update procurement.purchase_orders set status='APPROVED',updated_at=now(),updated_by=v_actor,version_no=version_no+1 where id=o.id and status in ('PARTIALLY_RECEIVED','RECEIVED'); perform procurement.emit_event('procurement.goods_receipt.reversed.v1','GOODS_RECEIPT',gr.id,o.legal_entity_id,o.business_unit_id,p_idempotency_key,jsonb_build_object('goods_receipt_id',gr.id,'reversal_movement_id',v_rev)); return v_rev; end $$;

create or replace function procurement.complete_sourcing_run(p_sourcing_run_id uuid,p_status text,p_result_summary jsonb default '{}'::jsonb)
returns uuid language plpgsql security definer set search_path=''
as $$
declare r procurement.sourcing_runs%rowtype; begin select * into r from procurement.sourcing_runs where id=p_sourcing_run_id for update; if r.id is null then raise exception 'NOT_FOUND'; end if; if not iam.has_permission('PROCUREMENT.MANAGE',null,r.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if; if r.status<>'RUNNING' or p_status not in ('COMPLETED','FAILED','CANCELLED') then raise exception 'PROCUREMENT_SOURCING_INVALID_STATE'; end if; update procurement.sourcing_runs set status=p_status,completed_at=now(),result_summary=coalesce(p_result_summary,'{}'::jsonb) where id=r.id; return r.id; end $$;

revoke execute on function procurement.create_purchase_order(uuid,uuid,uuid,uuid,text,date,date,char,text,text,jsonb,uuid) from public,anon,authenticated;
revoke execute on function procurement.submit_purchase_order(uuid) from public,anon,authenticated;
revoke execute on function procurement.approve_purchase_order(uuid,text) from public,anon,authenticated;
revoke execute on function procurement.reject_purchase_order(uuid,text) from public,anon,authenticated;
revoke execute on function procurement.cancel_purchase_order(uuid,text) from public,anon,authenticated;
revoke execute on function procurement.close_purchase_order(uuid) from public,anon,authenticated;
revoke execute on function procurement.create_goods_receipt(uuid,text,text,jsonb,text) from public,anon,authenticated;
revoke execute on function procurement.confirm_goods_receipt(uuid,text,text) from public,anon,authenticated;
revoke execute on function procurement.cancel_goods_receipt(uuid,text) from public,anon,authenticated;
revoke execute on function procurement.reverse_goods_receipt(uuid,text,text,text) from public,anon,authenticated;
revoke execute on function procurement.complete_sourcing_run(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function procurement.create_purchase_order(uuid,uuid,uuid,uuid,text,date,date,char,text,text,jsonb,uuid) to app_api;
grant execute on function procurement.submit_purchase_order(uuid) to app_api;
grant execute on function procurement.approve_purchase_order(uuid,text) to app_api;
grant execute on function procurement.reject_purchase_order(uuid,text) to app_api;
grant execute on function procurement.cancel_purchase_order(uuid,text) to app_api;
grant execute on function procurement.close_purchase_order(uuid) to app_api;
grant execute on function procurement.create_goods_receipt(uuid,text,text,jsonb,text) to app_api;
grant execute on function procurement.confirm_goods_receipt(uuid,text,text) to app_api;
grant execute on function procurement.cancel_goods_receipt(uuid,text) to app_api;
grant execute on function procurement.reverse_goods_receipt(uuid,text,text,text) to app_api;
grant execute on function procurement.complete_sourcing_run(uuid,text,jsonb) to app_api,app_worker;
