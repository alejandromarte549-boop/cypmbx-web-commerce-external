\set ON_ERROR_STOP on

-- CYPMBX LEGACY-R02C — Procurement Desktop lifecycle / integrity suite
-- F46/F48/F49 coverage: purchase order, approval, receipt, stock movement, idempotency.
begin;

insert into auth.users(
  id,aud,role,raw_user_meta_data,is_sso_user,is_anonymous,created_at,updated_at
) values (
  'f4600000-0000-0000-0000-000000000001','authenticated','authenticated',
  '{"display_name":"R02C CI Actor"}'::jsonb,false,false,now(),now()
);
insert into iam.memberships(id,user_id,scope_type,is_primary,status,valid_from)
values ('f4600000-0000-0000-0000-000000000002','f4600000-0000-0000-0000-000000000001','GLOBAL',true,'ACTIVE',now());
insert into iam.membership_roles(id,membership_id,role_id,status,valid_from,reason)
values ('f4600000-0000-0000-0000-000000000003','f4600000-0000-0000-0000-000000000002','40000000-0000-0000-0000-000000000001','ACTIVE',now(),'R02C lifecycle suite');
select set_config('request.jwt.claim.sub','f4600000-0000-0000-0000-000000000001',true);

insert into inventory.products(
  id,business_unit_id,uom_id,sku,name,product_type,serialized,lot_tracked,status,created_by
)
select 'f4600000-0000-0000-0000-000000000010','d1000000-0000-0000-0000-000000000001',
       u.id,'R02C-PRODUCT','R02C Product','STOCK',false,false,'ACTIVE',
       'f4600000-0000-0000-0000-000000000001'
from inventory.units_of_measure u where u.code='UNIT' and u.status='ACTIVE' limit 1;

insert into inventory.warehouses(
  id,legal_entity_id,business_unit_id,code,name,warehouse_type,status,allows_sales,allows_receipts,created_by
) values (
  'f4600000-0000-0000-0000-000000000011',
  'd0000000-0000-0000-0000-000000000001','d1000000-0000-0000-0000-000000000001',
  'R02C-WH','R02C Warehouse','STANDARD','ACTIVE',true,true,
  'f4600000-0000-0000-0000-000000000001'
);

insert into customer.parties(id,party_type,display_name,status,created_by)
values ('f4600000-0000-0000-0000-000000000020','ORGANIZATION','R02C Supplier','ACTIVE','f4600000-0000-0000-0000-000000000001');

insert into procurement.suppliers(
  id,business_unit_id,party_id,supplier_code,status,payment_terms_days,default_payment_mode,preferred,risk_flag,created_by
) values (
  'f4600000-0000-0000-0000-000000000021','d1000000-0000-0000-0000-000000000001',
  'f4600000-0000-0000-0000-000000000020','R02C-SUP','ACTIVE',30,'CREDIT',true,false,
  'f4600000-0000-0000-0000-000000000001'
);

insert into procurement.approval_policies(
  id,business_unit_id,policy_code,currency_code,min_amount,max_amount,required_permission_code,
  required_approvals,segregation_required,status,valid_from,created_by
) values (
  'f4600000-0000-0000-0000-000000000022','d1000000-0000-0000-0000-000000000001',
  'R02C-CI','DOP',0,null,'PROCUREMENT.APPROVE',1,false,'ACTIVE',now()-interval '1 day',
  'f4600000-0000-0000-0000-000000000001'
);

select api.procurement_desktop_order_create(
  'd0000000-0000-0000-0000-000000000001',
  'd1000000-0000-0000-0000-000000000001',
  'f4600000-0000-0000-0000-000000000021',
  'f4600000-0000-0000-0000-000000000011',
  'R02C-PO-001',current_date,current_date+5,'DOP','CREDIT','R02C-PO-IDEMP',
  jsonb_build_array(jsonb_build_object(
    'line_no',1,
    'product_id','f4600000-0000-0000-0000-000000000010',
    'quantity_ordered',5,
    'unit_cost',100,
    'discount_amount',0,
    'tax_amount',0,
    'promised_lead_days',5
  )),
  null
);

-- Idempotent replay must return same order.
select api.procurement_desktop_order_create(
  'd0000000-0000-0000-0000-000000000001',
  'd1000000-0000-0000-0000-000000000001',
  'f4600000-0000-0000-0000-000000000021',
  'f4600000-0000-0000-0000-000000000011',
  'R02C-PO-001',current_date,current_date+5,'DOP','CREDIT','R02C-PO-IDEMP',
  jsonb_build_array(jsonb_build_object(
    'line_no',1,'product_id','f4600000-0000-0000-0000-000000000010',
    'quantity_ordered',5,'unit_cost',100,'discount_amount',0,'tax_amount',0
  )),null
);

do $$
declare v_order uuid; v_stock numeric;
begin
  select id into v_order from procurement.purchase_orders where idempotency_key='R02C-PO-IDEMP';
  if v_order is null then raise exception 'R02C_ASSERT: order not created'; end if;
  if (select count(*) from procurement.purchase_orders where idempotency_key='R02C-PO-IDEMP')<>1 then
    raise exception 'R02C_ASSERT: order idempotency failed';
  end if;
  if (select total from procurement.purchase_orders where id=v_order)<>500 then
    raise exception 'R02C_ASSERT: order total expected 500';
  end if;
  select coalesce(sum(on_hand_qty),0) into v_stock from inventory.stock_balances where product_id='f4600000-0000-0000-0000-000000000010';
  if v_stock<>0 then raise exception 'R02C_ASSERT: purchase order changed stock before receipt'; end if;
end $$;

select api.procurement_desktop_order_action(
  (select id from procurement.purchase_orders where idempotency_key='R02C-PO-IDEMP'),
  'SUBMIT',null
);
select api.procurement_desktop_order_action(
  (select id from procurement.purchase_orders where idempotency_key='R02C-PO-IDEMP'),
  'APPROVE','R02C CI approval'
);

do $$
declare v_order uuid; v_detail jsonb;
begin
  select id into v_order from procurement.purchase_orders where idempotency_key='R02C-PO-IDEMP';
  if (select status from procurement.purchase_orders where id=v_order)<>'APPROVED' then
    raise exception 'R02C_ASSERT: order not approved';
  end if;
  v_detail:=api.procurement_desktop_order_detail(v_order);
  if jsonb_array_length(v_detail->'lines')<>1 then raise exception 'R02C_ASSERT: order detail lines missing'; end if;
  if (v_detail#>>'{lines,0,quantity_pending}')::numeric<>5 then raise exception 'R02C_ASSERT: pending qty expected 5'; end if;
end $$;

select api.procurement_desktop_receipt_create(
  (select id from procurement.purchase_orders where idempotency_key='R02C-PO-IDEMP'),
  'R02C-GR-001','R02C-GR-IDEMP',
  jsonb_build_array(jsonb_build_object(
    'purchase_order_line_id',(select id from procurement.purchase_order_lines where purchase_order_id=(select id from procurement.purchase_orders where idempotency_key='R02C-PO-IDEMP') limit 1),
    'quantity_received',5,'line_no',1,'metadata','{}'::jsonb
  )),
  'R02C receipt'
);

select api.procurement_desktop_receipt_confirm(
  (select id from procurement.goods_receipts where idempotency_key='R02C-GR-IDEMP'),
  'R02C-REC-MOVE','R02C-REC-IDEMP'
);

-- Idempotent confirmation returns same movement and must not duplicate stock.
select api.procurement_desktop_receipt_confirm(
  (select id from procurement.goods_receipts where idempotency_key='R02C-GR-IDEMP'),
  'R02C-REC-MOVE','R02C-REC-IDEMP'
);

do $$
declare v_order uuid; v_stock numeric; v_receipts int; v_orders int;
begin
  select id into v_order from procurement.purchase_orders where idempotency_key='R02C-PO-IDEMP';
  if (select status from procurement.purchase_orders where id=v_order)<>'RECEIVED' then
    raise exception 'R02C_ASSERT: order expected RECEIVED';
  end if;
  if (select status from procurement.goods_receipts where idempotency_key='R02C-GR-IDEMP')<>'CONFIRMED' then
    raise exception 'R02C_ASSERT: receipt expected CONFIRMED';
  end if;
  select coalesce(sum(on_hand_qty),0) into v_stock from inventory.stock_balances where product_id='f4600000-0000-0000-0000-000000000010';
  if v_stock<>5 then raise exception 'R02C_ASSERT: stock expected 5, got %',v_stock; end if;

  select count(*) into v_orders from api.procurement_desktop_orders('d1000000-0000-0000-0000-000000000001',null,100,0)
    where purchase_order_id=v_order;
  if v_orders<>1 then raise exception 'R02C_ASSERT: order list missing'; end if;

  select count(*) into v_receipts from api.procurement_desktop_receipts('d1000000-0000-0000-0000-000000000001',100,0)
    where purchase_order_id=v_order;
  if v_receipts<>1 then raise exception 'R02C_ASSERT: receipt list missing'; end if;

  if (select count(*) from inventory.stock_movements where source_domain='PROCUREMENT' and source_entity_type='GOODS_RECEIPT' and source_entity_id=(select id from procurement.goods_receipts where idempotency_key='R02C-GR-IDEMP'))<>1 then
    raise exception 'R02C_ASSERT: receipt must create exactly one inventory movement';
  end if;
end $$;

do $$
declare v_bad int;
begin
  select count(*) into v_bad
  from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='api'
    and p.proname in (
      'procurement_desktop_orders','procurement_desktop_order_detail','procurement_desktop_order_create',
      'procurement_desktop_order_action','procurement_desktop_receipts','procurement_desktop_receipt_create',
      'procurement_desktop_receipt_confirm'
    )
    and has_function_privilege('anon',p.oid,'EXECUTE');
  if v_bad<>0 then raise exception 'R02C_ASSERT: anon can execute procurement desktop functions'; end if;
end $$;

select 'LEGACY_R02C_PROCUREMENT_PASS' as result;
rollback;
