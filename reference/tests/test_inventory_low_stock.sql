\set ON_ERROR_STOP on

begin;

insert into auth.users(id,aud,role,raw_user_meta_data,is_sso_user,is_anonymous,created_at,updated_at) values
('fb000000-0000-0000-0000-000000000001','authenticated','authenticated','{"display_name":"R02C Admin"}'::jsonb,false,false,now(),now()),
('fb000000-0000-0000-0000-000000000002','authenticated','authenticated','{"display_name":"R02C Seller"}'::jsonb,false,false,now(),now());

insert into iam.memberships(id,user_id,scope_type,business_unit_id,is_primary,status,valid_from) values
('fb000000-0000-0000-0000-000000000010','fb000000-0000-0000-0000-000000000001','GLOBAL',null,true,'ACTIVE',now()),
('fb000000-0000-0000-0000-000000000011','fb000000-0000-0000-0000-000000000002','BUSINESS_UNIT','d1000000-0000-0000-0000-000000000001',true,'ACTIVE',now());

insert into iam.membership_roles(id,membership_id,role_id,status,valid_from,reason) values
('fb000000-0000-0000-0000-000000000020','fb000000-0000-0000-0000-000000000010','40000000-0000-0000-0000-000000000001','ACTIVE',now(),'R02C low stock admin'),
('fb000000-0000-0000-0000-000000000021','fb000000-0000-0000-0000-000000000011','4c000000-0000-0000-0000-000000000001','ACTIVE',now(),'R02C low stock seller');

select set_config('request.jwt.claim.sub','fb000000-0000-0000-0000-000000000001',true);
select set_config('app.business_unit_id','d1000000-0000-0000-0000-000000000001',true);
select set_config('app.legal_entity_id','d0000000-0000-0000-0000-000000000001',true);

insert into inventory.warehouses(
  id,legal_entity_id,business_unit_id,code,name,warehouse_type,status,
  allows_sales,allows_receipts,created_by
) values(
  'fb000000-0000-0000-0000-000000000030',
  'd0000000-0000-0000-0000-000000000001',
  'd1000000-0000-0000-0000-000000000001',
  'R02C-LOW','R02C Low Stock Warehouse','STANDARD','ACTIVE',
  true,true,'fb000000-0000-0000-0000-000000000001'
);

do $$
declare
  v_id uuid;
  v_detail jsonb;
begin
  select api.inventory_desktop_product_create_v2(
    'd1000000-0000-0000-0000-000000000001',
    'R02C-LOW-PRODUCT','R02C Low Stock Product',null,'STOCK',null,
    (select id from inventory.units_of_measure where code='UNIT' and status='ACTIVE' limit 1),
    false,false,null,2,5,20
  ) into v_id;

  if v_id is null then raise exception 'R02C_LOW_ASSERT: product create failed'; end if;

  v_detail:=api.inventory_desktop_product_detail(v_id);
  if (v_detail->>'critical_stock_qty')::numeric<>2
     or (v_detail->>'min_stock_qty')::numeric<>5
     or (v_detail->>'max_stock_qty')::numeric<>20 then
    raise exception 'R02C_LOW_ASSERT: product thresholds not persisted';
  end if;

  perform set_config('r02c.product_id',v_id::text,true);
end $$;

select inventory.post_movement(
  'd0000000-0000-0000-0000-000000000001',
  'd1000000-0000-0000-0000-000000000001',
  'INITIAL','R02C-LOW-INITIAL','R02C','LOW_STOCK',null,'R02C-LOW-INITIAL',
  jsonb_build_array(jsonb_build_object(
    'product_id',current_setting('r02c.product_id')::uuid,
    'warehouse_id','fb000000-0000-0000-0000-000000000030',
    'quantity_delta',4,
    'unit_cost_snapshot',0,
    'currency_code','DOP'
  )),
  'R02C low stock fixture',null
);

do $$
declare r record;
begin
  select * into r
  from api.inventory_desktop_low_stock(
    'd1000000-0000-0000-0000-000000000001','R02C-LOW',false,100,0
  )
  where product_id=current_setting('r02c.product_id')::uuid;

  if r.product_id is null then raise exception 'R02C_LOW_ASSERT: low stock row missing'; end if;
  if r.available_qty<>4 or r.stock_status<>'BAJO' or r.policy_status<>'CONFIGURED' then
    raise exception 'R02C_LOW_ASSERT: expected BAJO/4, got %/%',r.stock_status,r.available_qty;
  end if;
end $$;

select set_config('request.jwt.claim.sub','fb000000-0000-0000-0000-000000000002',true);

do $$
declare
  r record;
  denied boolean:=false;
  v_version bigint;
begin
  select * into r
  from api.inventory_desktop_low_stock(
    'd1000000-0000-0000-0000-000000000001','R02C-LOW',false,100,0
  )
  where product_id=current_setting('r02c.product_id')::uuid;
  if r.product_id is null or r.stock_status<>'BAJO' then
    raise exception 'R02C_LOW_ASSERT: seller cannot read safe low-stock status';
  end if;

  select version_no into v_version
  from inventory.products
  where id=current_setting('r02c.product_id')::uuid;

  begin
    perform api.inventory_desktop_product_stock_policy_set(
      current_setting('r02c.product_id')::uuid,v_version,4,5,20
    );
  exception when others then
    denied:=position('PERMISSION_DENIED' in sqlerrm)>0;
  end;
  if not denied then raise exception 'R02C_LOW_ASSERT: seller changed stock policy'; end if;
end $$;

select set_config('request.jwt.claim.sub','fb000000-0000-0000-0000-000000000001',true);

do $$
declare
  v_version bigint;
  r record;
begin
  select version_no into v_version
  from inventory.products
  where id=current_setting('r02c.product_id')::uuid;

  perform api.inventory_desktop_product_stock_policy_set(
    current_setting('r02c.product_id')::uuid,v_version,4,5,20
  );

  select * into r
  from api.inventory_desktop_low_stock(
    'd1000000-0000-0000-0000-000000000001','R02C-LOW',false,100,0
  )
  where product_id=current_setting('r02c.product_id')::uuid;

  if r.stock_status<>'CRITICO' then
    raise exception 'R02C_LOW_ASSERT: expected CRITICO after owner threshold, got %',r.stock_status;
  end if;
end $$;

do $$
declare v_bad int;
begin
  select count(*) into v_bad
  from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='api'
    and p.proname in (
      'inventory_desktop_product_create_v2',
      'inventory_desktop_product_update_v2',
      'inventory_desktop_product_stock_policy_set',
      'inventory_desktop_low_stock'
    )
    and has_function_privilege('anon',p.oid,'EXECUTE');

  if v_bad<>0 then raise exception 'R02C_LOW_ASSERT: anon can execute % low-stock APIs',v_bad; end if;
end $$;

select 'LEGACY_R02C_LOW_STOCK_PASS' as result;

rollback;
