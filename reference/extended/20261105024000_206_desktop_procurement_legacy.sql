-- CYPMBX LEGACY-R02C — Desktop Procurement order/receipt curated surface
-- Private procurement.* remains authoritative; browser receives only api.* wrappers.

create or replace function api.procurement_desktop_orders(
  p_business_unit_id uuid,
  p_status text default null,
  p_limit integer default 200,
  p_offset integer default 0
)
returns table(
  purchase_order_id uuid,
  order_number text,
  order_date date,
  expected_date date,
  supplier_id uuid,
  supplier_name text,
  warehouse_id uuid,
  warehouse_name text,
  payment_mode text,
  status text,
  currency_code text,
  subtotal numeric,
  discount_amount numeric,
  tax_amount numeric,
  total numeric,
  received_qty numeric,
  ordered_qty numeric,
  version_no bigint
)
language plpgsql stable security definer set search_path=''
as $$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('PROCUREMENT.READ',null,p_business_unit_id,null) then
    raise exception 'PERMISSION_DENIED';
  end if;
  if p_status is not null and upper(p_status) not in (
    'DRAFT','SUBMITTED','APPROVED','PARTIALLY_RECEIVED','RECEIVED','CANCELLED','CLOSED'
  ) then raise exception 'VALIDATION_ERROR: status'; end if;

  return query
  select
    po.id,
    po.order_number,
    po.order_date,
    po.expected_date,
    po.supplier_id,
    party.display_name,
    po.destination_warehouse_id,
    w.name,
    po.payment_mode,
    po.status,
    po.currency_code::text,
    po.subtotal,
    po.discount_amount,
    po.tax_amount,
    po.total,
    coalesce(rcv.received_qty,0),
    coalesce(ord.ordered_qty,0),
    po.version_no
  from procurement.purchase_orders po
  join procurement.suppliers s on s.id=po.supplier_id
  join customer.parties party on party.id=customer.resolve_party_id(s.party_id)
  join inventory.warehouses w on w.id=po.destination_warehouse_id
  left join lateral (
    select sum(pol.quantity_ordered) ordered_qty
    from procurement.purchase_order_lines pol
    where pol.purchase_order_id=po.id
  ) ord on true
  left join lateral (
    select sum(grl.quantity_received) received_qty
    from procurement.goods_receipt_lines grl
    join procurement.goods_receipts gr on gr.id=grl.goods_receipt_id
    where gr.purchase_order_id=po.id and gr.status='CONFIRMED'
  ) rcv on true
  where po.business_unit_id=p_business_unit_id
    and (p_status is null or po.status=upper(p_status))
  order by po.order_date desc,po.created_at desc
  limit greatest(1,least(coalesce(p_limit,200),1000))
  offset greatest(coalesce(p_offset,0),0);
end $$;

create or replace function api.procurement_desktop_order_detail(p_purchase_order_id uuid)
returns jsonb
language plpgsql stable security definer set search_path=''
as $$
declare
  v_bu uuid;
  v_result jsonb;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  select business_unit_id into v_bu
  from procurement.purchase_orders
  where id=p_purchase_order_id;
  if v_bu is null then raise exception 'NOT_FOUND'; end if;
  if not iam.has_permission('PROCUREMENT.READ',null,v_bu,null) then raise exception 'PERMISSION_DENIED'; end if;

  select jsonb_build_object(
    'purchase_order_id',po.id,
    'legal_entity_id',po.legal_entity_id,
    'business_unit_id',po.business_unit_id,
    'order_number',po.order_number,
    'order_date',po.order_date,
    'expected_date',po.expected_date,
    'supplier_id',po.supplier_id,
    'supplier_name',party.display_name,
    'warehouse_id',po.destination_warehouse_id,
    'warehouse_name',w.name,
    'currency_code',po.currency_code,
    'payment_mode',po.payment_mode,
    'status',po.status,
    'subtotal',po.subtotal,
    'discount_amount',po.discount_amount,
    'tax_amount',po.tax_amount,
    'total',po.total,
    'version_no',po.version_no,
    'lines',coalesce((
      select jsonb_agg(jsonb_build_object(
        'purchase_order_line_id',pol.id,
        'line_no',pol.line_no,
        'product_id',pol.product_id,
        'sku',p.sku,
        'product_name',p.name,
        'quantity_ordered',pol.quantity_ordered,
        'quantity_received',coalesce(rcv.received_qty,0),
        'quantity_pending',greatest(pol.quantity_ordered-coalesce(rcv.received_qty,0),0),
        'unit_cost',pol.unit_cost,
        'discount_amount',pol.discount_amount,
        'tax_amount',pol.tax_amount,
        'promised_lead_days',pol.promised_lead_days
      ) order by pol.line_no)
      from procurement.purchase_order_lines pol
      join inventory.products p on p.id=pol.product_id
      left join lateral (
        select sum(grl.quantity_received) received_qty
        from procurement.goods_receipt_lines grl
        join procurement.goods_receipts gr on gr.id=grl.goods_receipt_id
        where gr.purchase_order_id=po.id
          and grl.purchase_order_line_id=pol.id
          and gr.status='CONFIRMED'
      ) rcv on true
      where pol.purchase_order_id=po.id
    ),'[]'::jsonb)
  )
  into v_result
  from procurement.purchase_orders po
  join procurement.suppliers s on s.id=po.supplier_id
  join customer.parties party on party.id=customer.resolve_party_id(s.party_id)
  join inventory.warehouses w on w.id=po.destination_warehouse_id
  where po.id=p_purchase_order_id;

  return v_result;
end $$;

create or replace function api.procurement_desktop_order_create(
  p_legal_entity_id uuid,
  p_business_unit_id uuid,
  p_supplier_id uuid,
  p_destination_warehouse_id uuid,
  p_order_number text,
  p_order_date date,
  p_expected_date date,
  p_currency_code text,
  p_payment_mode text,
  p_idempotency_key text,
  p_lines jsonb,
  p_source_recommendation_id uuid default null
)
returns uuid
language plpgsql security definer set search_path=''
as $$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('PROCUREMENT.ORDER',p_legal_entity_id,p_business_unit_id,null) then
    raise exception 'PERMISSION_DENIED';
  end if;
  if length(btrim(coalesce(p_currency_code,'')))<>3 then raise exception 'VALIDATION_ERROR: currency'; end if;
  return procurement.create_purchase_order(
    p_legal_entity_id,p_business_unit_id,p_supplier_id,p_destination_warehouse_id,
    p_order_number,p_order_date,p_expected_date,upper(p_currency_code)::char(3),
    upper(p_payment_mode),p_idempotency_key,p_lines,p_source_recommendation_id
  );
end $$;

create or replace function api.procurement_desktop_order_action(
  p_purchase_order_id uuid,
  p_action text,
  p_reason text default null
)
returns uuid
language plpgsql security definer set search_path=''
as $$
declare
  v_action text:=upper(nullif(btrim(coalesce(p_action,'')),''));
  v_bu uuid;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  select business_unit_id into v_bu from procurement.purchase_orders where id=p_purchase_order_id;
  if v_bu is null then raise exception 'NOT_FOUND'; end if;

  if v_action='SUBMIT' then
    return procurement.submit_purchase_order(p_purchase_order_id);
  elsif v_action='APPROVE' then
    return procurement.approve_purchase_order(p_purchase_order_id,p_reason);
  elsif v_action='REJECT' then
    if nullif(btrim(coalesce(p_reason,'')),'') is null then raise exception 'VALIDATION_ERROR: reason'; end if;
    return procurement.reject_purchase_order(p_purchase_order_id,p_reason);
  elsif v_action='CANCEL' then
    if nullif(btrim(coalesce(p_reason,'')),'') is null then raise exception 'VALIDATION_ERROR: reason'; end if;
    return procurement.cancel_purchase_order(p_purchase_order_id,p_reason);
  elsif v_action='CLOSE' then
    return procurement.close_purchase_order(p_purchase_order_id);
  end if;
  raise exception 'VALIDATION_ERROR: action';
end $$;

create or replace function api.procurement_desktop_receipts(
  p_business_unit_id uuid,
  p_limit integer default 200,
  p_offset integer default 0
)
returns table(
  goods_receipt_id uuid,
  receipt_number text,
  status text,
  received_at timestamptz,
  confirmed_at timestamptz,
  purchase_order_id uuid,
  order_number text,
  supplier_name text,
  warehouse_name text,
  line_count bigint,
  quantity_received numeric,
  inventory_movement_id uuid,
  version_no bigint
)
language plpgsql stable security definer set search_path=''
as $$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('PROCUREMENT.READ',null,p_business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;

  return query
  select
    gr.id,gr.receipt_number,gr.status,gr.received_at,gr.confirmed_at,
    po.id,po.order_number,party.display_name,w.name,
    coalesce(lines.line_count,0),coalesce(lines.quantity_received,0),
    gr.inventory_movement_id,gr.version_no
  from procurement.goods_receipts gr
  join procurement.purchase_orders po on po.id=gr.purchase_order_id
  join procurement.suppliers s on s.id=po.supplier_id
  join customer.parties party on party.id=customer.resolve_party_id(s.party_id)
  join inventory.warehouses w on w.id=gr.warehouse_id
  left join lateral (
    select count(*) line_count,sum(grl.quantity_received) quantity_received
    from procurement.goods_receipt_lines grl
    where grl.goods_receipt_id=gr.id
  ) lines on true
  where po.business_unit_id=p_business_unit_id
  order by gr.received_at desc
  limit greatest(1,least(coalesce(p_limit,200),1000))
  offset greatest(coalesce(p_offset,0),0);
end $$;

create or replace function api.procurement_desktop_receipt_create(
  p_purchase_order_id uuid,
  p_receipt_number text,
  p_idempotency_key text,
  p_lines jsonb,
  p_notes text default null
)
returns uuid
language plpgsql security definer set search_path=''
as $$
declare v_bu uuid;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  select business_unit_id into v_bu from procurement.purchase_orders where id=p_purchase_order_id;
  if v_bu is null then raise exception 'NOT_FOUND'; end if;
  return procurement.create_goods_receipt(
    p_purchase_order_id,p_receipt_number,p_idempotency_key,p_lines,p_notes
  );
end $$;

create or replace function api.procurement_desktop_receipt_confirm(
  p_goods_receipt_id uuid,
  p_movement_number text,
  p_idempotency_key text
)
returns uuid
language plpgsql security definer set search_path=''
as $$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  return procurement.confirm_goods_receipt(p_goods_receipt_id,p_movement_number,p_idempotency_key);
end $$;

revoke all on function api.procurement_desktop_orders(uuid,text,integer,integer) from public,anon;
revoke all on function api.procurement_desktop_order_detail(uuid) from public,anon;
revoke all on function api.procurement_desktop_order_create(uuid,uuid,uuid,uuid,text,date,date,text,text,text,jsonb,uuid) from public,anon;
revoke all on function api.procurement_desktop_order_action(uuid,text,text) from public,anon;
revoke all on function api.procurement_desktop_receipts(uuid,integer,integer) from public,anon;
revoke all on function api.procurement_desktop_receipt_create(uuid,text,text,jsonb,text) from public,anon;
revoke all on function api.procurement_desktop_receipt_confirm(uuid,text,text) from public,anon;

grant execute on function api.procurement_desktop_orders(uuid,text,integer,integer) to authenticated;
grant execute on function api.procurement_desktop_order_detail(uuid) to authenticated;
grant execute on function api.procurement_desktop_order_create(uuid,uuid,uuid,uuid,text,date,date,text,text,text,jsonb,uuid) to authenticated;
grant execute on function api.procurement_desktop_order_action(uuid,text,text) to authenticated;
grant execute on function api.procurement_desktop_receipts(uuid,integer,integer) to authenticated;
grant execute on function api.procurement_desktop_receipt_create(uuid,text,text,jsonb,text) to authenticated;
grant execute on function api.procurement_desktop_receipt_confirm(uuid,text,text) to authenticated;
