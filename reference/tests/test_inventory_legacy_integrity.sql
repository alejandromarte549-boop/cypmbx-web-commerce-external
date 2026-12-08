\set ON_ERROR_STOP on

begin;

insert into auth.users(id,aud,role,raw_user_meta_data,is_sso_user,is_anonymous,created_at,updated_at)
values(
  'fb100000-0000-0000-0000-000000000001',
  'authenticated','authenticated',
  '{"display_name":"R02C Integrity Actor"}'::jsonb,
  false,false,now(),now()
);

insert into iam.memberships(id,user_id,scope_type,is_primary,status,valid_from)
values(
  'fb100000-0000-0000-0000-000000000002',
  'fb100000-0000-0000-0000-000000000001',
  'GLOBAL',true,'ACTIVE',now()
);

insert into iam.membership_roles(id,membership_id,role_id,status,valid_from,reason)
values(
  'fb100000-0000-0000-0000-000000000003',
  'fb100000-0000-0000-0000-000000000002',
  '40000000-0000-0000-0000-000000000001',
  'ACTIVE',now(),'LEGACY-R02C inventory integrity'
);

select set_config('request.jwt.claim.sub','fb100000-0000-0000-0000-000000000001',true);
select set_config('app.business_unit_id','d1000000-0000-0000-0000-000000000001',true);
select set_config('app.legal_entity_id','d0000000-0000-0000-0000-000000000001',true);

insert into inventory.products(
  id,business_unit_id,uom_id,sku,name,product_type,serialized,lot_tracked,status,created_by
)
select
  'fb100000-0000-0000-0000-000000000010',
  'd1000000-0000-0000-0000-000000000001',
  u.id,'R02C-INTEGRITY','R02C Integrity Product','STOCK',false,false,'ACTIVE',
  'fb100000-0000-0000-0000-000000000001'
from inventory.units_of_measure u
where u.code='UNIT' and u.status='ACTIVE'
limit 1;

insert into inventory.warehouses(
  id,legal_entity_id,business_unit_id,code,name,warehouse_type,status,
  allows_sales,allows_receipts,created_by
) values
(
  'fb100000-0000-0000-0000-000000000020',
  'd0000000-0000-0000-0000-000000000001',
  'd1000000-0000-0000-0000-000000000001',
  'R02C-SRC','R02C Source','STANDARD','ACTIVE',true,true,
  'fb100000-0000-0000-0000-000000000001'
),
(
  'fb100000-0000-0000-0000-000000000021',
  'd0000000-0000-0000-0000-000000000001',
  'd1000000-0000-0000-0000-000000000001',
  'R02C-DST','R02C Destination','STANDARD','ACTIVE',true,true,
  'fb100000-0000-0000-0000-000000000001'
);

select inventory.post_movement(
  'd0000000-0000-0000-0000-000000000001',
  'd1000000-0000-0000-0000-000000000001',
  'INITIAL','R02C-INTEGRITY-INITIAL','R02C','INTEGRITY',null,
  'R02C-INTEGRITY-INITIAL',
  jsonb_build_array(jsonb_build_object(
    'product_id','fb100000-0000-0000-0000-000000000010',
    'warehouse_id','fb100000-0000-0000-0000-000000000020',
    'quantity_delta',10,
    'unit_cost_snapshot',100,
    'currency_code','DOP'
  )),
  'R02C integrity initial stock',null
);

do $$
declare
  v_transfer uuid;
  v_version bigint;
  v_source numeric;
  v_destination numeric;
  v_failed boolean:=false;
begin
  v_transfer:=inventory.create_transfer_order(
    'd1000000-0000-0000-0000-000000000001',
    'R02C-TRANSFER-001',
    'fb100000-0000-0000-0000-000000000020',
    'fb100000-0000-0000-0000-000000000021',
    'R02C-TRANSFER-001',
    jsonb_build_array(jsonb_build_object(
      'line_no',1,
      'product_id','fb100000-0000-0000-0000-000000000010',
      'requested_qty',6
    ))
  );

  select version_no into v_version
  from inventory.transfer_orders
  where id=v_transfer;

  v_version:=inventory.transition_transfer_order(v_transfer,'REQUEST',v_version,'R02C integrity');
  v_version:=inventory.transition_transfer_order(v_transfer,'APPROVE',v_version,'R02C integrity');
  v_version:=inventory.transition_transfer_order(v_transfer,'DISPATCH',v_version,'R02C integrity');
  v_version:=inventory.transition_transfer_order(v_transfer,'RECEIVE',v_version,'R02C integrity');

  if not exists(
    select 1
    from inventory.transfer_orders
    where id=v_transfer
      and status='RECEIVED'
      and received_at is not null
  ) then
    raise exception 'R02C_INTEGRITY_ASSERT: transfer did not reach RECEIVED';
  end if;

  select coalesce(on_hand_qty,0) into v_source
  from inventory.stock_balances
  where product_id='fb100000-0000-0000-0000-000000000010'
    and warehouse_id='fb100000-0000-0000-0000-000000000020';

  select coalesce(on_hand_qty,0) into v_destination
  from inventory.stock_balances
  where product_id='fb100000-0000-0000-0000-000000000010'
    and warehouse_id='fb100000-0000-0000-0000-000000000021';

  if v_source<>4 or v_destination<>6 then
    raise exception 'R02C_INTEGRITY_ASSERT: transfer balances source %, destination %',v_source,v_destination;
  end if;

  if not exists(
    select 1 from inventory.stock_movements
    where source_domain='INVENTORY'
      and source_entity_type='TRANSFER_ORDER'
      and source_entity_id=v_transfer
      and movement_type='TRANSFER_OUT'
      and status='POSTED'
  ) or not exists(
    select 1 from inventory.stock_movements
    where source_domain='INVENTORY'
      and source_entity_type='TRANSFER_ORDER'
      and source_entity_id=v_transfer
      and movement_type='TRANSFER_IN'
      and status='POSTED'
  ) then
    raise exception 'R02C_INTEGRITY_ASSERT: transfer movement trace incomplete';
  end if;

  begin
    perform inventory.post_movement(
      'd0000000-0000-0000-0000-000000000001',
      'd1000000-0000-0000-0000-000000000001',
      'SALE_OUT','R02C-OVERDRAW','R02C','INTEGRITY',null,
      'R02C-OVERDRAW',
      jsonb_build_array(jsonb_build_object(
        'product_id','fb100000-0000-0000-0000-000000000010',
        'warehouse_id','fb100000-0000-0000-0000-000000000020',
        'quantity_delta',-5
      )),
      'R02C must reject negative stock',null
    );
  exception when others then
    v_failed:=true;
  end;

  if not v_failed then
    raise exception 'R02C_INTEGRITY_ASSERT: negative stock operation was accepted';
  end if;

  select coalesce(on_hand_qty,0) into v_source
  from inventory.stock_balances
  where product_id='fb100000-0000-0000-0000-000000000010'
    and warehouse_id='fb100000-0000-0000-0000-000000000020';

  if v_source<>4 then
    raise exception 'R02C_INTEGRITY_ASSERT: rejected movement changed source stock to %',v_source;
  end if;

  if exists(
    select 1 from inventory.stock_balances
    where product_id='fb100000-0000-0000-0000-000000000010'
      and on_hand_qty<0
  ) then
    raise exception 'R02C_INTEGRITY_ASSERT: negative stock exists';
  end if;

  if (
    select coalesce(sum(on_hand_qty),0)
    from inventory.stock_balances
    where product_id='fb100000-0000-0000-0000-000000000010'
  )<>10 then
    raise exception 'R02C_INTEGRITY_ASSERT: stock conservation failed';
  end if;

  if not exists(
    select 1 from audit.events
    where entity_type='TRANSFER_ORDER'
      and entity_id=v_transfer
      and action='RECEIVE_TRANSFER'
  ) then
    raise exception 'R02C_INTEGRITY_ASSERT: transfer audit event missing';
  end if;
end $$;

select 'LEGACY_R02C_INVENTORY_INTEGRITY_PASS' as result;

rollback;
