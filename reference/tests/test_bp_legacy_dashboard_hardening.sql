\set ON_ERROR_STOP on

begin;

insert into auth.users(id,aud,role,raw_user_meta_data,is_sso_user,is_anonymous,created_at,updated_at) values
('fa100000-0000-0000-0000-000000000001','authenticated','authenticated','{"display_name":"R02B Admin"}'::jsonb,false,false,now(),now()),
('fa100000-0000-0000-0000-000000000002','authenticated','authenticated','{"display_name":"R02B Seller"}'::jsonb,false,false,now(),now()),
('fa100000-0000-0000-0000-000000000003','authenticated','authenticated','{"display_name":"R02B Manager"}'::jsonb,false,false,now(),now());

insert into iam.memberships(id,user_id,scope_type,business_unit_id,is_primary,status,valid_from) values
('fa100000-0000-0000-0000-000000000010','fa100000-0000-0000-0000-000000000001','GLOBAL',null,true,'ACTIVE',now()),
('fa100000-0000-0000-0000-000000000011','fa100000-0000-0000-0000-000000000002','BUSINESS_UNIT','d1000000-0000-0000-0000-000000000001',true,'ACTIVE',now()),
('fa100000-0000-0000-0000-000000000012','fa100000-0000-0000-0000-000000000003','BUSINESS_UNIT','d1000000-0000-0000-0000-000000000001',true,'ACTIVE',now());

insert into iam.membership_roles(id,membership_id,role_id,status,valid_from,reason) values
('fa100000-0000-0000-0000-000000000020','fa100000-0000-0000-0000-000000000010','40000000-0000-0000-0000-000000000001','ACTIVE',now(),'R02B admin'),
('fa100000-0000-0000-0000-000000000021','fa100000-0000-0000-0000-000000000011','4c000000-0000-0000-0000-000000000001','ACTIVE',now(),'R02B seller'),
('fa100000-0000-0000-0000-000000000022','fa100000-0000-0000-0000-000000000012','4c000000-0000-0000-0000-000000000003','ACTIVE',now(),'R02B manager');

select set_config('request.jwt.claim.sub','fa100000-0000-0000-0000-000000000001',true);
select set_config('app.business_unit_id','d1000000-0000-0000-0000-000000000001',true);
select set_config('app.legal_entity_id','d0000000-0000-0000-0000-000000000001',true);

insert into inventory.products(
  id,business_unit_id,uom_id,sku,name,product_type,serialized,lot_tracked,status,
  min_stock_qty,max_stock_qty,created_by
)
select
  'fa100000-0000-0000-0000-000000000100',
  'd1000000-0000-0000-0000-000000000001',
  u.id,'R02B-DASH','R02B Dashboard Product','STOCK',false,false,'ACTIVE',
  10,20,'fa100000-0000-0000-0000-000000000001'
from inventory.units_of_measure u
where u.code='UNIT' and u.status='ACTIVE'
limit 1;

insert into inventory.warehouses(
  id,legal_entity_id,business_unit_id,code,name,warehouse_type,status,
  allows_sales,allows_receipts,created_by
) values(
  'fa100000-0000-0000-0000-000000000101',
  'd0000000-0000-0000-0000-000000000001',
  'd1000000-0000-0000-0000-000000000001',
  'R02B-DASH-WH','R02B Dashboard Warehouse','STANDARD','ACTIVE',
  true,true,'fa100000-0000-0000-0000-000000000001'
);

insert into inventory.cost_versions(
  id,product_id,cost_type,amount,currency_code,effective_at,source_domain,source_entity_type,created_by
) values(
  'fa100000-0000-0000-0000-000000000102',
  'fa100000-0000-0000-0000-000000000100',
  'ACTUAL',100,'DOP',now()-interval '1 day','R02B','FIXTURE',
  'fa100000-0000-0000-0000-000000000001'
);

select inventory.post_movement(
  'd0000000-0000-0000-0000-000000000001',
  'd1000000-0000-0000-0000-000000000001',
  'INITIAL','R02B-DASH-INITIAL','R02B','FIXTURE',null,'R02B-DASH-INITIAL',
  jsonb_build_array(jsonb_build_object(
    'product_id','fa100000-0000-0000-0000-000000000100',
    'warehouse_id','fa100000-0000-0000-0000-000000000101',
    'quantity_delta',5,'unit_cost_snapshot',100,'currency_code','DOP'
  )),
  'R02B dashboard fixture',null
);

insert into bp.profiles(id,business_unit_id,code,name,status,created_by,updated_by)
values(
  'fa100000-0000-0000-0000-000000000110',
  'd1000000-0000-0000-0000-000000000001',
  'R02B-DASH-BP','R02B Dashboard BP','ACTIVE',
  'fa100000-0000-0000-0000-000000000001','fa100000-0000-0000-0000-000000000001'
);

insert into bp.profile_versions(
  id,profile_id,version_no,status,opening_pct,closing_pct,rounding_mode,rounding_increment,
  valid_from,published_at,published_by,created_by
) values(
  'fa100000-0000-0000-0000-000000000111',
  'fa100000-0000-0000-0000-000000000110',
  1,'PUBLISHED',0.50,0.20,'CEILING',50,now()-interval '1 day',now()-interval '1 day',
  'fa100000-0000-0000-0000-000000000001','fa100000-0000-0000-0000-000000000001'
);

update bp.profiles set current_profile_version_id='fa100000-0000-0000-0000-000000000111'
where id='fa100000-0000-0000-0000-000000000110';

insert into bp.product_assignments(
  id,product_id,profile_id,profile_version_id,cost_version_id,cost_snapshot,status,
  valid_from,assigned_by,created_by,updated_by
) values(
  'fa100000-0000-0000-0000-000000000112',
  'fa100000-0000-0000-0000-000000000100',
  'fa100000-0000-0000-0000-000000000110',
  'fa100000-0000-0000-0000-000000000111',
  'fa100000-0000-0000-0000-000000000102',100,'VALIDATED',now()-interval '1 day',
  'fa100000-0000-0000-0000-000000000001','fa100000-0000-0000-0000-000000000001',
  'fa100000-0000-0000-0000-000000000001'
);

insert into bp.price_levels(
  id,product_assignment_id,profile_version_id,price_level,percentage,raw_price,final_price,
  authority_required,created_by
) values(
  'fa100000-0000-0000-0000-000000000113',
  'fa100000-0000-0000-0000-000000000112',
  'fa100000-0000-0000-0000-000000000111',
  5,0.35,135,150,'NONE','fa100000-0000-0000-0000-000000000001'
);

insert into bp.model_cycles(
  id,product_id,product_assignment_id,profile_version_id,period_start,period_end,
  initial_stock,purchased_units,available_units,units_sold,final_stock,average_cost,
  revenue,profit,average_price,average_price_level,rotation_rate,conversion_rate,inventory_days,
  confidence_pct,status,created_by,updated_by
) values(
  'fa100000-0000-0000-0000-000000000114',
  'fa100000-0000-0000-0000-000000000100',
  'fa100000-0000-0000-0000-000000000112',
  'fa100000-0000-0000-0000-000000000111',
  current_date-29,current_date,10,0,10,5,5,100,1000,500,200,5,0.6667,0.5,15,
  80,'PUBLISHED','fa100000-0000-0000-0000-000000000001','fa100000-0000-0000-0000-000000000001'
);

insert into bp.performance_scores(
  id,model_cycle_id,product_id,period_start,period_end,score,components,
  policy_version_no,policy_snapshot,created_by
) values(
  'fa100000-0000-0000-0000-000000000115',
  'fa100000-0000-0000-0000-000000000114',
  'fa100000-0000-0000-0000-000000000100',
  current_date-29,current_date,88.50,'{"ROTATION_RATE":{"component_score":90}}'::jsonb,
  1,'{"fixture":true}'::jsonb,'fa100000-0000-0000-0000-000000000001'
);

insert into bp.recommendations(
  id,product_id,current_assignment_id,current_profile_version_id,recommended_profile_id,
  recommendation_type,confidence_pct,reason,source_cycle_id,status,created_by
) values(
  'fa100000-0000-0000-0000-000000000116',
  'fa100000-0000-0000-0000-000000000100',
  'fa100000-0000-0000-0000-000000000112',
  'fa100000-0000-0000-0000-000000000111',
  'fa100000-0000-0000-0000-000000000110',
  'MANTENER_BP',80,'R02B dashboard recommendation',
  'fa100000-0000-0000-0000-000000000114','NEW',
  'fa100000-0000-0000-0000-000000000001'
);

do $$
begin
  if not exists(
    select 1 from audit.events
    where actor_user_id='fa100000-0000-0000-0000-000000000001'
      and action='INSERT_PRODUCTS'
      and entity_id='fa100000-0000-0000-0000-000000000100'
  ) then raise exception 'R02B_HARDEN_ASSERT: product audit trigger missing'; end if;
end $$;

select set_config('request.jwt.claim.sub','fa100000-0000-0000-0000-000000000002',true);

do $$
declare v_prices bigint; denied boolean:=false; rep jsonb;
begin
  select count(*) into v_prices
  from api.bp_product_prices(
    'd1000000-0000-0000-0000-000000000001',
    'fa100000-0000-0000-0000-000000000100',
    20
  );
  if v_prices<>1 then raise exception 'R02B_HARDEN_ASSERT: seller safe price unavailable'; end if;

  begin
    perform api.bp_product_dashboard(
      'd1000000-0000-0000-0000-000000000001',
      'fa100000-0000-0000-0000-000000000100'
    );
  exception when others then
    denied:=position('PERMISSION_DENIED' in sqlerrm)>0;
  end;
  if not denied then raise exception 'R02B_HARDEN_ASSERT: seller accessed financial product dashboard'; end if;

  rep:=api.cyp_legacy_report(
    'd1000000-0000-0000-0000-000000000001','LOW_STOCK',null,null,100
  );
  if not exists(
    select 1 from jsonb_array_elements(rep->'rows') x
    where x->>'product_id'='fa100000-0000-0000-0000-000000000100'
      and x->>'stock_status'='BAJO'
  ) then raise exception 'R02B_HARDEN_ASSERT: physical low-stock report incorrect'; end if;

  denied:=false;
  begin
    perform api.cyp_legacy_report(
      'd1000000-0000-0000-0000-000000000001','COSTS',null,null,100
    );
  exception when others then
    denied:=position('PERMISSION_DENIED' in sqlerrm)>0;
  end;
  if not denied then raise exception 'R02B_HARDEN_ASSERT: seller accessed costs'; end if;
end $$;

select set_config('request.jwt.claim.sub','fa100000-0000-0000-0000-000000000003',true);

do $$
declare v jsonb; g jsonb; rep jsonb;
begin
  v:=api.bp_product_dashboard(
    'd1000000-0000-0000-0000-000000000001',
    'fa100000-0000-0000-0000-000000000100'
  );
  if (v->>'current_cost')::numeric<>100 then
    raise exception 'R02B_HARDEN_ASSERT: management cost missing';
  end if;
  if (v#>>'{latest_cycle,performance_score}')::numeric<>88.50 then
    raise exception 'R02B_HARDEN_ASSERT: performance score missing';
  end if;
  if v#>>'{recommendation,type}'<>'MANTENER_BP' then
    raise exception 'R02B_HARDEN_ASSERT: recommendation missing';
  end if;

  g:=api.bp_general_dashboard('d1000000-0000-0000-0000-000000000001');
  if g->'risk' is null or g#>'{summary,rotation}' is null then
    raise exception 'R02B_HARDEN_ASSERT: general dashboard intelligence incomplete';
  end if;

  rep:=api.cyp_legacy_report(
    'd1000000-0000-0000-0000-000000000001','COSTS',now()-interval '7 days',now()+interval '1 day',100
  );
  if not exists(
    select 1 from jsonb_array_elements(rep->'rows') x
    where x->>'product_id'='fa100000-0000-0000-0000-000000000100'
      and (x->>'current_cost')::numeric=100
  ) then raise exception 'R02B_HARDEN_ASSERT: costs report incorrect'; end if;

  rep:=api.cyp_legacy_report(
    'd1000000-0000-0000-0000-000000000001','MONTHLY',null,null,100
  );
  if jsonb_typeof(rep->'rows')<>'array' then
    raise exception 'R02B_HARDEN_ASSERT: monthly report invalid';
  end if;

  rep:=api.cyp_legacy_report(
    'd1000000-0000-0000-0000-000000000001','DAYS_90',null,null,100
  );
  if jsonb_typeof(rep->'rows')<>'array' then
    raise exception 'R02B_HARDEN_ASSERT: 90-day report invalid';
  end if;

  rep:=api.cyp_legacy_report(
    'd1000000-0000-0000-0000-000000000001','LOTS',null,null,100
  );
  if jsonb_typeof(rep->'rows')<>'array' then
    raise exception 'R02B_HARDEN_ASSERT: lots report invalid';
  end if;
end $$;

do $$
declare v_bad integer;
begin
  select count(*) into v_bad
  from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='api'
    and p.proname in (
      'bp_product_dashboard','bp_general_dashboard','bp_purchase_dashboard',
      'bp_supplier_dashboard','cyp_legacy_report'
    )
    and has_function_privilege('anon',p.oid,'EXECUTE');
  if v_bad<>0 then raise exception 'R02B_HARDEN_ASSERT: anon dashboard/report APIs %',v_bad; end if;

  if not exists(
    select 1 from pg_trigger t join pg_class c on c.oid=t.tgrelid
    join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='procurement' and c.relname='purchase_orders'
      and t.tgname='cyp_audit_purchase_orders' and not t.tgisinternal
  ) then raise exception 'R02B_HARDEN_ASSERT: purchase-order audit trigger missing'; end if;
end $$;

select 'LEGACY_R02B_HARDENING_PASS' as result;

rollback;
