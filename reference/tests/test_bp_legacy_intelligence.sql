\set ON_ERROR_STOP on

-- CYPMBX LEGACY-R02A — Behavioral suite for F27–F38 intelligence bridge.
-- All fixtures are transaction-scoped and rolled back.

begin;

insert into auth.users(
  id,aud,role,raw_user_meta_data,is_sso_user,is_anonymous,created_at,updated_at
) values (
  'f3800000-0000-0000-0000-000000000001',
  'authenticated','authenticated',
  '{"display_name":"Legacy R02A CI Actor"}'::jsonb,
  false,false,now(),now()
);

insert into iam.memberships(
  id,user_id,scope_type,is_primary,status,valid_from
) values (
  'f3800000-0000-0000-0000-000000000002',
  'f3800000-0000-0000-0000-000000000001',
  'GLOBAL',true,'ACTIVE',now()
);

insert into iam.membership_roles(
  id,membership_id,role_id,status,valid_from,reason
) values (
  'f3800000-0000-0000-0000-000000000003',
  'f3800000-0000-0000-0000-000000000002',
  '40000000-0000-0000-0000-000000000001',
  'ACTIVE',now(),'LEGACY-R02A behavioral suite'
);

select set_config('request.jwt.claim.sub','f3800000-0000-0000-0000-000000000001',true);

do $$
begin
  if auth.uid()<>'f3800000-0000-0000-0000-000000000001'::uuid then
    raise exception 'R02A_ASSERT: auth context not established';
  end if;
  if not iam.has_permission('BP.MODEL.CONFIGURE',null,'d1000000-0000-0000-0000-000000000001',null) then
    raise exception 'R02A_ASSERT: fixture actor missing BP.MODEL.CONFIGURE';
  end if;
  if not exists(select 1 from inventory.units_of_measure where code='UNIT' and status='ACTIVE') then
    raise exception 'R02A_ASSERT: UNIT missing';
  end if;
  if not exists(select 1 from platform.currencies where code='DOP' and active) then
    raise exception 'R02A_ASSERT: DOP missing';
  end if;
end $$;

-- F28/F29/F30/F36/F37/F38 policy is owner-configured. Fixture values exist only in this rollback test.
select api.bp_intelligence_policy_set(
  'd1000000-0000-0000-0000-000000000001',
  '{
    "capital":{"slow_days":30,"high_days":60,"critical_days":90},
    "replenishment":{
      "lookback_days":30,
      "min_history_units":1,
      "priority_coverage_days":10,
      "normal_coverage_days":60,
      "target_coverage_days":90,
      "min_margin_pct":0.20
    },
    "predictive":{
      "min_cycles":1,
      "min_units_sold":1,
      "min_confidence_pct":70,
      "comparable_cost_tolerance_pct":20,
      "comparable_discount_pct":10,
      "weights":{"cycles":0.30,"sales":0.30,"stability":0.40}
    }
  }'::jsonb
);

do $$
declare v jsonb;
begin
  v:=api.bp_intelligence_policy_get('d1000000-0000-0000-0000-000000000001');
  if not coalesce((v->>'configured')::boolean,false) then
    raise exception 'R02A_ASSERT: intelligence policy not configured';
  end if;
end $$;

insert into inventory.products(
  id,business_unit_id,uom_id,sku,name,product_type,serialized,lot_tracked,status,created_by
)
select
  'f3800000-0000-0000-0000-000000000010',
  'd1000000-0000-0000-0000-000000000001',
  u.id,'R02A-PRODUCT','R02A Product','STOCK',false,false,'ACTIVE',
  'f3800000-0000-0000-0000-000000000001'
from inventory.units_of_measure u
where u.code='UNIT' and u.status='ACTIVE'
limit 1;

insert into inventory.warehouses(
  id,legal_entity_id,business_unit_id,code,name,warehouse_type,status,
  allows_sales,allows_receipts,created_by
) values (
  'f3800000-0000-0000-0000-000000000011',
  'd0000000-0000-0000-0000-000000000001',
  'd1000000-0000-0000-0000-000000000001',
  'R02A-WH','R02A Warehouse','STANDARD','ACTIVE',true,true,
  'f3800000-0000-0000-0000-000000000001'
);

insert into inventory.cost_versions(
  id,product_id,cost_type,amount,currency_code,effective_at,source_domain,source_entity_type,created_by
) values (
  'f3800000-0000-0000-0000-000000000012',
  'f3800000-0000-0000-0000-000000000010',
  'ACTUAL',100,'DOP',now()-interval '70 days','LEGACY_R02A','FIXTURE',
  'f3800000-0000-0000-0000-000000000001'
);

select inventory.post_movement(
  'd0000000-0000-0000-0000-000000000001',
  'd1000000-0000-0000-0000-000000000001',
  'INITIAL','R02A-INITIAL','LEGACY_R02A','FIXTURE',null,
  'R02A-INITIAL',
  jsonb_build_array(jsonb_build_object(
    'product_id','f3800000-0000-0000-0000-000000000010',
    'warehouse_id','f3800000-0000-0000-0000-000000000011',
    'quantity_delta',10,
    'unit_cost_snapshot',100,
    'currency_code','DOP'
  )),
  'R02A fixture initial stock',null
);

select inventory.post_movement(
  'd0000000-0000-0000-0000-000000000001',
  'd1000000-0000-0000-0000-000000000001',
  'SALE_OUT','R02A-SALE','LEGACY_R02A','FIXTURE',null,
  'R02A-SALE',
  jsonb_build_array(jsonb_build_object(
    'product_id','f3800000-0000-0000-0000-000000000010',
    'warehouse_id','f3800000-0000-0000-0000-000000000011',
    'quantity_delta',-4,
    'unit_cost_snapshot',100,
    'currency_code','DOP'
  )),
  'R02A fixture sale',null
);

insert into bp.profiles(
  id,business_unit_id,code,name,status,created_by,updated_by
) values (
  'f3800000-0000-0000-0000-000000000030',
  'd1000000-0000-0000-0000-000000000001',
  'BP99','R02A BP99','ACTIVE',
  'f3800000-0000-0000-0000-000000000001',
  'f3800000-0000-0000-0000-000000000001'
);

insert into bp.profile_versions(
  id,profile_id,version_no,status,opening_pct,closing_pct,rounding_mode,rounding_increment,
  valid_from,published_at,published_by,created_by
) values (
  'f3800000-0000-0000-0000-000000000031',
  'f3800000-0000-0000-0000-000000000030',
  1,'PUBLISHED',0.50,0.20,'CEILING',50,
  now()-interval '90 days',now()-interval '90 days',
  'f3800000-0000-0000-0000-000000000001',
  'f3800000-0000-0000-0000-000000000001'
);

update bp.profiles
set current_profile_version_id='f3800000-0000-0000-0000-000000000031'
where id='f3800000-0000-0000-0000-000000000030';

insert into bp.product_assignments(
  id,product_id,profile_id,profile_version_id,cost_version_id,cost_snapshot,status,
  valid_from,assigned_by,created_by,updated_by
) values (
  'f3800000-0000-0000-0000-000000000032',
  'f3800000-0000-0000-0000-000000000010',
  'f3800000-0000-0000-0000-000000000030',
  'f3800000-0000-0000-0000-000000000031',
  'f3800000-0000-0000-0000-000000000012',
  100,'VALIDATED',now()-interval '70 days',
  'f3800000-0000-0000-0000-000000000001',
  'f3800000-0000-0000-0000-000000000001',
  'f3800000-0000-0000-0000-000000000001'
);

insert into bp.price_levels(
  id,product_assignment_id,profile_version_id,price_level,percentage,raw_price,final_price,
  authority_required,created_by
) values (
  'f3800000-0000-0000-0000-000000000033',
  'f3800000-0000-0000-0000-000000000032',
  'f3800000-0000-0000-0000-000000000031',
  5,0.36666667,136.666667,150,'NONE',
  'f3800000-0000-0000-0000-000000000001'
);

insert into bp.sales_tracking(
  id,source_sale_ref,product_id,product_name_snapshot,product_assignment_id,profile_version_id,
  price_level_id,cost_snapshot,raw_price_snapshot,final_price,sale_price,profit_amount,
  quantity,transaction_type,commercial_modality,source,sale_date
) values (
  'f3800000-0000-0000-0000-000000000034',
  'R02A-HIST-SALE',
  'f3800000-0000-0000-0000-000000000010',
  'R02A Product',
  'f3800000-0000-0000-0000-000000000032',
  'f3800000-0000-0000-0000-000000000031',
  'f3800000-0000-0000-0000-000000000033',
  100,150,150,200,400,4,
  'SALE','CASH','LEGACY_R02A',now()-interval '5 days'
);

insert into customer.parties(
  id,party_type,display_name,status,created_by
) values
(
  'f3800000-0000-0000-0000-000000000040',
  'ORGANIZATION','R02A Supplier','ACTIVE',
  'f3800000-0000-0000-0000-000000000001'
),
(
  'f3800000-0000-0000-0000-000000000041',
  'PERSON','R02A Customer','ACTIVE',
  'f3800000-0000-0000-0000-000000000001'
);

insert into procurement.suppliers(
  id,business_unit_id,party_id,supplier_code,status,payment_terms_days,
  default_payment_mode,preferred,risk_flag,created_by
) values (
  'f3800000-0000-0000-0000-000000000042',
  'd1000000-0000-0000-0000-000000000001',
  'f3800000-0000-0000-0000-000000000040',
  'R02A-SUP','ACTIVE',30,'CREDIT',true,false,
  'f3800000-0000-0000-0000-000000000001'
);

insert into procurement.supplier_products(
  id,supplier_id,product_id,supplier_sku,status,min_order_qty,order_multiple,
  lead_time_days,availability_status,created_by
) values (
  'f3800000-0000-0000-0000-000000000043',
  'f3800000-0000-0000-0000-000000000042',
  'f3800000-0000-0000-0000-000000000010',
  'R02A-SKU','ACTIVE',1,1,5,'AVAILABLE',
  'f3800000-0000-0000-0000-000000000001'
);

insert into procurement.supplier_quotations(
  id,supplier_id,quotation_number,quoted_at,valid_until,currency_code,
  purchase_mode,status,source_type,created_by
) values (
  'f3800000-0000-0000-0000-000000000044',
  'f3800000-0000-0000-0000-000000000042',
  'R02A-QUOTE',now()-interval '1 day',now()+interval '30 days','DOP',
  'CREDIT','ACCEPTED','SYSTEM',
  'f3800000-0000-0000-0000-000000000001'
);

insert into procurement.supplier_quotation_lines(
  id,supplier_quotation_id,line_no,supplier_product_id,product_id,
  unit_cost,min_qty,lead_time_days,availability_status
) values (
  'f3800000-0000-0000-0000-000000000045',
  'f3800000-0000-0000-0000-000000000044',1,
  'f3800000-0000-0000-0000-000000000043',
  'f3800000-0000-0000-0000-000000000010',
  90,1,5,'AVAILABLE'
);

-- F28/F29 model cycle.
select api.bp_model_cycle_run(
  'd1000000-0000-0000-0000-000000000001',
  'f3800000-0000-0000-0000-000000000010',
  (current_date-29),
  current_date
);

do $$
declare r bp.model_cycles%rowtype;
begin
  select * into r from bp.model_cycles
  where product_id='f3800000-0000-0000-0000-000000000010'
    and period_start=current_date-29 and period_end=current_date;
  if r.id is null or r.status<>'PUBLISHED' then
    raise exception 'R02A_ASSERT: model cycle missing';
  end if;
  if r.initial_stock<>0 or r.final_stock<>6 or r.units_sold<>4 then
    raise exception 'R02A_ASSERT: model cycle quantities incorrect: initial %, final %, sold %',
      r.initial_stock,r.final_stock,r.units_sold;
  end if;
  if coalesce(r.rotation_rate,0)<=0 then
    raise exception 'R02A_ASSERT: rotation must be positive, got %',r.rotation_rate;
  end if;
  if abs(coalesce(r.average_price_level,0)-5)>0.0001 then
    raise exception 'R02A_ASSERT: P average expected 5, got %',r.average_price_level;
  end if;
end $$;

-- F33 viable cost.
do $$
declare v numeric;
begin
  v:=api.bp_viable_cost_calculate(
    'd1000000-0000-0000-0000-000000000001',200,0.20
  );
  if abs(v-166.6666666667)>0.001 then
    raise exception 'R02A_ASSERT: viable cost incorrect: %',v;
  end if;
end $$;

-- F32 simulation. Must generate 10 price levels for BP99 and never apply anything.
do $$
declare v jsonb;
begin
  v:=api.bp_cost_simulate(
    'd1000000-0000-0000-0000-000000000001',
    'f3800000-0000-0000-0000-000000000010',
    120,200,0.20
  );
  if v->>'risk_level'<>'LOW' then
    raise exception 'R02A_ASSERT: simulation risk expected LOW: %',v;
  end if;
  -- Other canonical BP profiles are seeded; assert only the isolated fixture.
  if (
    select count(*)
    from jsonb_array_elements(v#>'{result,profiles}') as p(item)
    where p.item->>'profile_code'='BP99'
  )<>10 then
    raise exception 'R02A_ASSERT: simulation expected 10 levels for BP99';
  end if;
  if (
    select count(distinct (p.item->>'price_level')::integer)
    from jsonb_array_elements(v#>'{result,profiles}') as p(item)
    where p.item->>'profile_code'='BP99'
      and (p.item->>'price_level')::integer between 1 and 10
  )<>10 then
    raise exception 'R02A_ASSERT: BP99 levels must cover 1..10';
  end if;
  if coalesce((v#>>'{result,automatic_application}')::boolean,true) then
    raise exception 'R02A_ASSERT: simulation must never auto-apply';
  end if;
end $$;

-- F36 capital immobilized.
do $$
declare r record;
begin
  select * into r
  from api.bp_capital_immobilized(
    'd1000000-0000-0000-0000-000000000001',
    'f3800000-0000-0000-0000-000000000010',
    10
  );
  if r.product_id is null then raise exception 'R02A_ASSERT: capital row missing'; end if;
  if r.on_hand_qty<>6 or r.immobilized_capital<>600 then
    raise exception 'R02A_ASSERT: capital values incorrect';
  end if;
  if r.age_method<>'FIFO_INFLOW_PROXY' then
    raise exception 'R02A_ASSERT: capital age method must be explicit';
  end if;
  if r.risk_level<>'LOW' then
    raise exception 'R02A_ASSERT: fresh fixture risk expected LOW, got %',r.risk_level;
  end if;
end $$;

-- F37 replenishment intelligence.
do $$
declare r record;
begin
  select * into r
  from api.bp_replenishment_intelligence(
    'd1000000-0000-0000-0000-000000000001',10
  )
  where product_id='f3800000-0000-0000-0000-000000000010';

  if r.product_id is null then raise exception 'R02A_ASSERT: replenishment row missing'; end if;
  if r.recommendation_type<>'NORMAL' then
    raise exception 'R02A_ASSERT: expected NORMAL replenishment, got %',r.recommendation_type;
  end if;
  if r.recommended_qty<>6 then
    raise exception 'R02A_ASSERT: expected replenishment qty 6, got %',r.recommended_qty;
  end if;
  if r.recommended_supplier_id<>'f3800000-0000-0000-0000-000000000042'::uuid then
    raise exception 'R02A_ASSERT: supplier recommendation incorrect';
  end if;
end $$;

select api.bp_replenishment_generate('d1000000-0000-0000-0000-000000000001');

do $$
begin
  if not exists(
    select 1 from procurement.purchase_recommendations
    where business_unit_id='d1000000-0000-0000-0000-000000000001'
      and product_id='f3800000-0000-0000-0000-000000000010'
      and source_model_version='LEGACY-R02-F37-v1'
      and recommendation_type='NORMAL'
      and recommended_qty=6
      and status='NEW'
  ) then
    raise exception 'R02A_ASSERT: F37 purchase recommendation not materialized';
  end if;
end $$;

-- F35 supplier intelligence generator over canonical tables.
select api.bp_supplier_analysis_run(
  'd1000000-0000-0000-0000-000000000001',
  current_date-29,current_date
);

do $$
declare r bp.supplier_analysis%rowtype;
begin
  select * into r from bp.supplier_analysis
  where supplier_id='f3800000-0000-0000-0000-000000000042'
    and product_id='f3800000-0000-0000-0000-000000000010'
    and period_start=current_date-29 and period_end=current_date;
  if r.id is null then raise exception 'R02A_ASSERT: supplier analysis missing'; end if;
  if r.proposed_cost<>90 or r.current_cost<>100 then
    raise exception 'R02A_ASSERT: supplier costs incorrect';
  end if;
  if r.recommendation<>'VIABLE' or r.risk_level<>'LOW' then
    raise exception 'R02A_ASSERT: supplier recommendation expected VIABLE/LOW';
  end if;
end $$;

-- F38 predictive level 1: enough own history; explainable and advisory.
do $$
declare r record;
begin
  select * into r
  from api.bp_predictive_level1(
    'd1000000-0000-0000-0000-000000000001',
    'f3800000-0000-0000-0000-000000000010',
    10
  );
  if r.prediction_status<>'READY' then
    raise exception 'R02A_ASSERT: predictive expected READY, got %',r.prediction_status;
  end if;
  if r.evidence_source<>'OWN_HISTORY' or r.suggested_bp_code<>'BP99' or r.probable_price_level<>5 then
    raise exception 'R02A_ASSERT: predictive result incorrect';
  end if;
  if r.confidence_pct<70 then
    raise exception 'R02A_ASSERT: predictive confidence below policy threshold';
  end if;
  if position('advisory' in lower(r.explanation))=0 then
    raise exception 'R02A_ASSERT: predictive output must state advisory behavior';
  end if;
end $$;

insert into commercial.seller_profiles(
  id,employee_id,user_id,business_unit_id,seller_code,status,created_by,updated_by
) values (
  'f3800000-0000-0000-0000-000000000049',
  'f3800000-0000-0000-0000-000000000048',
  'f3800000-0000-0000-0000-000000000001',
  'd1000000-0000-0000-0000-000000000001',
  'R02A-SELLER','ACTIVE',
  'f3800000-0000-0000-0000-000000000001',
  'f3800000-0000-0000-0000-000000000001'
);

-- F39–F43 dashboards and reports over the same certified facts.
do $$
declare v jsonb; r record;
begin
  v:=api.bp_product_dashboard(
    'd1000000-0000-0000-0000-000000000001',
    'f3800000-0000-0000-0000-000000000010'
  );
  if (v->>'current_cost')::numeric<>100
     or (v#>>'{stock,on_hand}')::numeric<>6
     or (v#>>'{sales_30,units}')::numeric<>4
     or (v#>>'{sales_30,profit}')::numeric<>400 then
    raise exception 'R02B_ASSERT: product dashboard facts incorrect: %',v;
  end if;

  v:=api.bp_general_dashboard('d1000000-0000-0000-0000-000000000001');
  if (v#>>'{summary,products}')::int<1
     or (v#>>'{summary,sales_units_30}')::numeric<4
     or (v#>>'{summary,profit_30}')::numeric<400 then
    raise exception 'R02B_ASSERT: general dashboard facts incorrect: %',v;
  end if;

  select * into r from api.bp_purchase_dashboard(
    'd1000000-0000-0000-0000-000000000001',10
  ) where product_id='f3800000-0000-0000-0000-000000000010';
  if r.product_id is null or r.recommendation_type<>'NORMAL' or r.recommended_qty<>6 then
    raise exception 'R02B_ASSERT: purchase dashboard incorrect';
  end if;

  select * into r from api.bp_supplier_dashboard(
    'd1000000-0000-0000-0000-000000000001',10
  ) where product_id='f3800000-0000-0000-0000-000000000010';
  if r.product_id is null or r.recommendation<>'VIABLE' or r.current_cost<>100 or r.proposed_cost<>90 then
    raise exception 'R02B_ASSERT: supplier dashboard incorrect';
  end if;

  v:=api.cyp_legacy_report(
    'd1000000-0000-0000-0000-000000000001','PRODUCT_CATALOG',null,null,100
  );
  if (v->>'row_count')::int<1 then raise exception 'R02B_ASSERT: catalog report empty'; end if;

  v:=api.cyp_legacy_report(
    'd1000000-0000-0000-0000-000000000001','BP_SALES',now()-interval '30 days',now()+interval '1 day',100
  );
  if (v->>'row_count')::int<1 then raise exception 'R02B_ASSERT: BP sales report empty'; end if;

  v:=api.cyp_legacy_report(
    'd1000000-0000-0000-0000-000000000001','IMMOBILIZED_CAPITAL',null,null,100
  );
  if (v->>'row_count')::int<1 then raise exception 'R02B_ASSERT: immobilized capital report empty'; end if;
end $$;

-- F44 role matrix: runtime checks, not UI-only hiding.
do $$
begin
  if (select count(*) from iam.roles where code in ('CYP_VENDEDOR','CYP_LIDER','CYP_GERENCIA','CYP_ADMIN') and status='ACTIVE')<>4 then
    raise exception 'R02B_ASSERT: canonical CYP roles missing';
  end if;
  if exists(
    select 1
    from iam.roles r
    join iam.role_permissions rp on rp.role_id=r.id and rp.status='ACTIVE'
    join iam.permissions p on p.id=rp.permission_id
    where r.code in ('CYP_VENDEDOR','CYP_LIDER')
      and p.code in ('BP.COSTS.READ','BP.RESULTS.READ','BP.PROCUREMENT_INTELLIGENCE.READ','BP.SIMULATIONS.EXECUTE')
  ) then raise exception 'R02B_ASSERT: Seller/Leader financial privacy violated'; end if;
end $$;

insert into auth.users(
  id,aud,role,raw_user_meta_data,is_sso_user,is_anonymous,created_at,updated_at
) values (
  'f3800000-0000-0000-0000-000000000060',
  'authenticated','authenticated','{"display_name":"R02B Seller"}'::jsonb,false,false,now(),now()
);
insert into iam.memberships(
  id,user_id,scope_type,business_unit_id,is_primary,status,valid_from
) values (
  'f3800000-0000-0000-0000-000000000061',
  'f3800000-0000-0000-0000-000000000060',
  'BUSINESS_UNIT','d1000000-0000-0000-0000-000000000001',true,'ACTIVE',now()
);
insert into iam.membership_roles(
  id,membership_id,role_id,status,valid_from,reason
)
select
  'f3800000-0000-0000-0000-000000000062',
  'f3800000-0000-0000-0000-000000000061',
  r.id,'ACTIVE',now(),'R02B seller privacy test'
from iam.roles r where r.code='CYP_VENDEDOR';

select set_config('request.jwt.claim.sub','f3800000-0000-0000-0000-000000000060',true);

do $$
declare v_count int; v_denied boolean:=false;
begin
  select count(*) into v_count
  from api.bp_product_prices(
    'd1000000-0000-0000-0000-000000000001',
    'f3800000-0000-0000-0000-000000000010',20
  );
  if v_count<1 then raise exception 'R02B_ASSERT: Seller cannot read authorized selling prices'; end if;

  begin
    perform api.bp_product_dashboard(
      'd1000000-0000-0000-0000-000000000001',
      'f3800000-0000-0000-0000-000000000010'
    );
  exception when others then
    if sqlerrm='PERMISSION_DENIED' then v_denied:=true; else raise; end if;
  end;
  if not v_denied then raise exception 'R02B_ASSERT: Seller can read cost/profit dashboard'; end if;

  if iam.has_permission('BP.COSTS.READ',null,'d1000000-0000-0000-0000-000000000001',null) then
    raise exception 'R02B_ASSERT: Seller has BP.COSTS.READ at runtime';
  end if;
end $$;

insert into auth.users(
  id,aud,role,raw_user_meta_data,is_sso_user,is_anonymous,created_at,updated_at
) values (
  'f3800000-0000-0000-0000-000000000063',
  'authenticated','authenticated','{"display_name":"R02B Leader"}'::jsonb,false,false,now(),now()
);
insert into iam.memberships(
  id,user_id,scope_type,business_unit_id,is_primary,status,valid_from
) values (
  'f3800000-0000-0000-0000-000000000064',
  'f3800000-0000-0000-0000-000000000063',
  'BUSINESS_UNIT','d1000000-0000-0000-0000-000000000001',true,'ACTIVE',now()
);
insert into iam.membership_roles(
  id,membership_id,role_id,status,valid_from,reason
)
select
  'f3800000-0000-0000-0000-000000000065',
  'f3800000-0000-0000-0000-000000000064',
  r.id,'ACTIVE',now(),'R02B leader hierarchy test'
from iam.roles r where r.code='CYP_LIDER';

select set_config('request.jwt.claim.sub','f3800000-0000-0000-0000-000000000063',true);
do $$
begin
  if not iam.has_permission('BP.AUTH.LIDER',null,'d1000000-0000-0000-0000-000000000001',null) then
    raise exception 'R02B_ASSERT: Leader lacks P6-P8 authority';
  end if;
  if iam.has_permission('BP.AUTH.GERENCIA',null,'d1000000-0000-0000-0000-000000000001',null) then
    raise exception 'R02B_ASSERT: Leader incorrectly has P9-P10 authority';
  end if;
  if iam.has_permission('BP.COSTS.READ',null,'d1000000-0000-0000-0000-000000000001',null) then
    raise exception 'R02B_ASSERT: Leader has cost visibility';
  end if;
end $$;

select set_config('request.jwt.claim.sub','f3800000-0000-0000-0000-000000000001',true);

-- F45 uses the canonical audit center; all R02A mutating commands write audit events.
do $$
begin
  if not exists(
    select 1 from audit.events
    where entity_domain in ('BP','PROCUREMENT')
      and entity_id in (
        'd1000000-0000-0000-0000-000000000001'::uuid,
        'f3800000-0000-0000-0000-000000000010'::uuid
      )
  ) then raise exception 'R02B_ASSERT: expected BP/Procurement audit evidence missing'; end if;
end $$;

-- F27 tracking synchronization from completed canonical Sales.
insert into sales.sales_orders(
  id,business_unit_id,legal_entity_id,party_id,seller_profile_id,order_number,commercial_mode,status,
  currency_code,subtotal,discount_amount,tax_amount,total,idempotency_key,
  created_at,created_by,processed_at,processed_by
) values (
  'f3800000-0000-0000-0000-000000000050',
  'd1000000-0000-0000-0000-000000000001',
  'd0000000-0000-0000-0000-000000000001',
  'f3800000-0000-0000-0000-000000000041',
  'f3800000-0000-0000-0000-000000000049',
  'R02A-ORDER','CASH','COMPLETED','DOP',
  400,0,0,400,'R02A-ORDER',
  now()-interval '1 hour',
  'f3800000-0000-0000-0000-000000000001',
  now()-interval '30 minutes',
  'f3800000-0000-0000-0000-000000000001'
);

insert into sales.sales_order_lines(
  id,sales_order_id,line_no,line_type,product_id,description_snapshot,quantity,
  cost_snapshot,bp_assignment_id,bp_profile_version_id,price_level_id,
  mathematical_price_snapshot,unit_price,discount_amount,tax_rate_snapshot,tax_amount,
  subtotal,total,fulfillment_status,created_by
) values (
  'f3800000-0000-0000-0000-000000000051',
  'f3800000-0000-0000-0000-000000000050',1,'PRODUCT',
  'f3800000-0000-0000-0000-000000000010','R02A Product',2,
  100,
  'f3800000-0000-0000-0000-000000000032',
  'f3800000-0000-0000-0000-000000000031',
  'f3800000-0000-0000-0000-000000000033',
  150,200,0,0,0,400,400,'COMPLETED',
  'f3800000-0000-0000-0000-000000000001'
);

do $$
declare v integer;
begin
  v:=api.bp_sales_tracking_sync(
    'd1000000-0000-0000-0000-000000000001',
    now()-interval '2 hours',now()+interval '1 hour'
  );
  if v<>1 then raise exception 'R02A_ASSERT: tracking sync expected 1 row, got %',v; end if;
  if not exists(
    select 1 from bp.sales_tracking
    where source_sale_ref='f3800000-0000-0000-0000-000000000050'
      and product_id='f3800000-0000-0000-0000-000000000010'
      and quantity=2 and sale_price=200 and profit_amount=200
  ) then raise exception 'R02A_ASSERT: canonical Sales tracking snapshot incorrect'; end if;
end $$;

-- No browser anonymous execution on new curated APIs.
do $$
declare v_bad integer;
begin
  select count(*) into v_bad
  from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='api'
    and p.proname in (
      'bp_intelligence_policy_get','bp_intelligence_policy_set','bp_sales_tracking_sync',
      'bp_model_cycle_run','bp_viable_cost_calculate','bp_cost_simulate',
      'bp_capital_immobilized','bp_replenishment_intelligence','bp_replenishment_generate',
      'bp_supplier_analysis_run','bp_predictive_level1'
    )
    and has_function_privilege('anon',p.oid,'EXECUTE');
  if v_bad<>0 then raise exception 'R02A_ASSERT: anon can execute % new intelligence APIs',v_bad; end if;
end $$;

select 'LEGACY_R02A_INTELLIGENCE_PASS' as result;

rollback;
