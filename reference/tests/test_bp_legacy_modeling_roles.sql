\set ON_ERROR_STOP on

begin;

-- Super Admin test actor.
insert into auth.users(id,aud,role,raw_user_meta_data,is_sso_user,is_anonymous,created_at,updated_at)
values('f3900000-0000-0000-0000-000000000001','authenticated','authenticated',
'{"display_name":"R02B Super Admin"}'::jsonb,false,false,now(),now());

insert into iam.memberships(id,user_id,scope_type,is_primary,status,valid_from)
values('f3900000-0000-0000-0000-000000000002','f3900000-0000-0000-0000-000000000001',
'GLOBAL',true,'ACTIVE',now());

insert into iam.membership_roles(id,membership_id,role_id,status,valid_from,reason)
values('f3900000-0000-0000-0000-000000000003','f3900000-0000-0000-0000-000000000002',
'40000000-0000-0000-0000-000000000001','ACTIVE',now(),'R02B behavioral suite');

-- Role actors.
insert into auth.users(id,aud,role,raw_user_meta_data,is_sso_user,is_anonymous,created_at,updated_at) values
('f3900000-0000-0000-0000-000000000010','authenticated','authenticated','{"display_name":"R02B Seller"}'::jsonb,false,false,now(),now()),
('f3900000-0000-0000-0000-000000000011','authenticated','authenticated','{"display_name":"R02B Leader"}'::jsonb,false,false,now(),now()),
('f3900000-0000-0000-0000-000000000012','authenticated','authenticated','{"display_name":"R02B Manager"}'::jsonb,false,false,now(),now());

insert into iam.memberships(id,user_id,scope_type,business_unit_id,is_primary,status,valid_from) values
('f3900000-0000-0000-0000-000000000020','f3900000-0000-0000-0000-000000000010','BUSINESS_UNIT','d1000000-0000-0000-0000-000000000001',true,'ACTIVE',now()),
('f3900000-0000-0000-0000-000000000021','f3900000-0000-0000-0000-000000000011','BUSINESS_UNIT','d1000000-0000-0000-0000-000000000001',true,'ACTIVE',now()),
('f3900000-0000-0000-0000-000000000022','f3900000-0000-0000-0000-000000000012','BUSINESS_UNIT','d1000000-0000-0000-0000-000000000001',true,'ACTIVE',now());

insert into iam.membership_roles(id,membership_id,role_id,status,valid_from,reason) values
('f3900000-0000-0000-0000-000000000030','f3900000-0000-0000-0000-000000000020','4c000000-0000-0000-0000-000000000001','ACTIVE',now(),'R02B seller'),
('f3900000-0000-0000-0000-000000000031','f3900000-0000-0000-0000-000000000021','4c000000-0000-0000-0000-000000000002','ACTIVE',now(),'R02B leader'),
('f3900000-0000-0000-0000-000000000032','f3900000-0000-0000-0000-000000000022','4c000000-0000-0000-0000-000000000003','ACTIVE',now(),'R02B manager');

select set_config('request.jwt.claim.sub','f3900000-0000-0000-0000-000000000010',true);
do $$
begin
  if not iam.has_permission('BP.PRICES.READ',null,'d1000000-0000-0000-0000-000000000001',null)
     or not iam.has_permission('BP.PRICES.SELECT',null,'d1000000-0000-0000-0000-000000000001',null)
     or not iam.has_permission('BP.AUTH.REQUEST',null,'d1000000-0000-0000-0000-000000000001',null) then
    raise exception 'R02B_ASSERT: seller safe pricing surface incomplete';
  end if;
  if iam.has_permission('BP.COSTS.READ',null,'d1000000-0000-0000-0000-000000000001',null)
     or iam.has_permission('BP.RESULTS.READ',null,'d1000000-0000-0000-0000-000000000001',null)
     or iam.has_permission('BP.PROCUREMENT_INTELLIGENCE.READ',null,'d1000000-0000-0000-0000-000000000001',null) then
    raise exception 'R02B_ASSERT: seller financial privacy violated';
  end if;
end $$;

select set_config('request.jwt.claim.sub','f3900000-0000-0000-0000-000000000011',true);
do $$
begin
  if not iam.has_permission('BP.AUTH.LIDER',null,'d1000000-0000-0000-0000-000000000001',null) then
    raise exception 'R02B_ASSERT: leader P6-P8 missing';
  end if;
  if iam.has_permission('BP.AUTH.GERENCIA',null,'d1000000-0000-0000-0000-000000000001',null)
     or iam.has_permission('BP.COSTS.READ',null,'d1000000-0000-0000-0000-000000000001',null)
     or iam.has_permission('BP.RESULTS.READ',null,'d1000000-0000-0000-0000-000000000001',null) then
    raise exception 'R02B_ASSERT: leader financial/gerencia boundary violated';
  end if;
end $$;

select set_config('request.jwt.claim.sub','f3900000-0000-0000-0000-000000000012',true);
do $$
begin
  if not iam.has_permission('BP.AUTH.GERENCIA',null,'d1000000-0000-0000-0000-000000000001',null)
     or not iam.has_permission('BP.COSTS.READ',null,'d1000000-0000-0000-0000-000000000001',null)
     or not iam.has_permission('BP.RESULTS.READ',null,'d1000000-0000-0000-0000-000000000001',null)
     or not iam.has_permission('BP.PROCUREMENT_INTELLIGENCE.READ',null,'d1000000-0000-0000-0000-000000000001',null) then
    raise exception 'R02B_ASSERT: management decision surface incomplete';
  end if;
end $$;

select set_config('request.jwt.claim.sub','f3900000-0000-0000-0000-000000000001',true);

-- Configure temporary R02A predictive policy to support F31 test.
select api.bp_intelligence_policy_set(
'd1000000-0000-0000-0000-000000000001',
'{
  "capital":{"slow_days":30,"high_days":60,"critical_days":90},
  "replenishment":{"lookback_days":30,"min_history_units":1,"priority_coverage_days":10,
    "normal_coverage_days":60,"target_coverage_days":90,"min_margin_pct":0.20},
  "predictive":{"min_cycles":1,"min_units_sold":1,"min_confidence_pct":50,
    "comparable_cost_tolerance_pct":20,"comparable_discount_pct":10,
    "weights":{"cycles":0.3,"sales":0.3,"stability":0.4}}
}'::jsonb
);

select api.bp_model_score_policy_set(
'd1000000-0000-0000-0000-000000000001',
'{"metrics":[
  {"metric":"ROTATION_RATE","weight":0.40,"direction":"HIGHER_BETTER"},
  {"metric":"MARGIN_PCT","weight":0.30,"direction":"HIGHER_BETTER"},
  {"metric":"CAPITAL_IMMOBILIZED","weight":0.30,"direction":"LOWER_BETTER"}
]}'::jsonb
);

select api.bp_recommendation_rules_set(
'd1000000-0000-0000-0000-000000000001',
'{"rules":[
  {"priority":1,"recommendation_type":"MANTENER_BP",
   "conditions":[{"field":"PERFORMANCE_SCORE","op":"GTE","value":0}],
   "recommended_profile_strategy":"PREDICTIVE",
   "reason":"R02B deterministic test rule"}
]}'::jsonb
);

insert into inventory.products(id,business_unit_id,uom_id,sku,name,product_type,serialized,lot_tracked,status,created_by)
select 'f3900000-0000-0000-0000-000000000100','d1000000-0000-0000-0000-000000000001',
u.id,'R02B-A','R02B Product A','STOCK',false,false,'ACTIVE','f3900000-0000-0000-0000-000000000001'
from inventory.units_of_measure u where u.code='UNIT' and u.status='ACTIVE' limit 1;

insert into inventory.products(id,business_unit_id,uom_id,sku,name,product_type,serialized,lot_tracked,status,created_by)
select 'f3900000-0000-0000-0000-000000000101','d1000000-0000-0000-0000-000000000001',
u.id,'R02B-B','R02B Product B','STOCK',false,false,'ACTIVE','f3900000-0000-0000-0000-000000000001'
from inventory.units_of_measure u where u.code='UNIT' and u.status='ACTIVE' limit 1;

insert into inventory.cost_versions(id,product_id,cost_type,amount,currency_code,effective_at,source_domain,source_entity_type,created_by) values
('f3900000-0000-0000-0000-000000000102','f3900000-0000-0000-0000-000000000100','ACTUAL',100,'DOP',now()-interval '60 days','R02B','FIXTURE','f3900000-0000-0000-0000-000000000001'),
('f3900000-0000-0000-0000-000000000103','f3900000-0000-0000-0000-000000000101','ACTUAL',100,'DOP',now()-interval '60 days','R02B','FIXTURE','f3900000-0000-0000-0000-000000000001');

insert into bp.profiles(id,business_unit_id,code,name,status,created_by,updated_by)
values('f3900000-0000-0000-0000-000000000110','d1000000-0000-0000-0000-000000000001',
'R02B-BP','R02B BP','ACTIVE','f3900000-0000-0000-0000-000000000001','f3900000-0000-0000-0000-000000000001');

insert into bp.profile_versions(
id,profile_id,version_no,status,opening_pct,closing_pct,rounding_mode,rounding_increment,
valid_from,published_at,published_by,created_by
) values(
'f3900000-0000-0000-0000-000000000111','f3900000-0000-0000-0000-000000000110',
1,'PUBLISHED',0.50,0.20,'CEILING',50,now()-interval '60 days',now()-interval '60 days',
'f3900000-0000-0000-0000-000000000001','f3900000-0000-0000-0000-000000000001'
);

update bp.profiles set current_profile_version_id='f3900000-0000-0000-0000-000000000111'
where id='f3900000-0000-0000-0000-000000000110';

insert into bp.product_assignments(
id,product_id,profile_id,profile_version_id,cost_version_id,cost_snapshot,status,valid_from,
assigned_by,created_by,updated_by
) values
('f3900000-0000-0000-0000-000000000120','f3900000-0000-0000-0000-000000000100',
'f3900000-0000-0000-0000-000000000110','f3900000-0000-0000-0000-000000000111',
'f3900000-0000-0000-0000-000000000102',100,'VALIDATED',now()-interval '60 days',
'f3900000-0000-0000-0000-000000000001','f3900000-0000-0000-0000-000000000001','f3900000-0000-0000-0000-000000000001'),
('f3900000-0000-0000-0000-000000000121','f3900000-0000-0000-0000-000000000101',
'f3900000-0000-0000-0000-000000000110','f3900000-0000-0000-0000-000000000111',
'f3900000-0000-0000-0000-000000000103',100,'VALIDATED',now()-interval '60 days',
'f3900000-0000-0000-0000-000000000001','f3900000-0000-0000-0000-000000000001','f3900000-0000-0000-0000-000000000001');

insert into bp.model_cycles(
id,product_id,product_assignment_id,profile_version_id,period_start,period_end,
initial_stock,purchased_units,available_units,units_sold,final_stock,average_cost,
revenue,profit,average_price,average_price_level,rotation_rate,conversion_rate,inventory_days,
confidence_pct,status,created_by,updated_by
) values
('f3900000-0000-0000-0000-000000000130','f3900000-0000-0000-0000-000000000100',
'f3900000-0000-0000-0000-000000000120','f3900000-0000-0000-0000-000000000111',
current_date-29,current_date,10,0,10,8,2,100,1600,800,200,5,1.3333,0.8,7.5,90,'PUBLISHED',
'f3900000-0000-0000-0000-000000000001','f3900000-0000-0000-0000-000000000001'),
('f3900000-0000-0000-0000-000000000131','f3900000-0000-0000-0000-000000000101',
'f3900000-0000-0000-0000-000000000121','f3900000-0000-0000-0000-000000000111',
current_date-29,current_date,10,0,10,2,8,100,300,100,150,7,0.2222,0.2,120,60,'PUBLISHED',
'f3900000-0000-0000-0000-000000000001','f3900000-0000-0000-0000-000000000001');

do $$
declare v integer; a numeric; b numeric;
begin
  v:=api.bp_performance_scores_recalculate('d1000000-0000-0000-0000-000000000001',current_date-29,current_date);
  if v<>2 then raise exception 'R02B_ASSERT: score update count %, expected 2',v; end if;
  select score into a from bp.performance_scores where model_cycle_id='f3900000-0000-0000-0000-000000000130' order by policy_version_no desc limit 1;
  select score into b from bp.performance_scores where model_cycle_id='f3900000-0000-0000-0000-000000000131' order by policy_version_no desc limit 1;
  if a is null or b is null or a<=b or a<0 or a>100 or b<0 or b>100 then
    raise exception 'R02B_ASSERT: invalid performance scores A %, B %',a,b;
  end if;
end $$;

do $$
declare v integer; rid uuid; assignment_before uuid; assignment_after uuid;
begin
  select id into assignment_before from bp.product_assignments
  where product_id='f3900000-0000-0000-0000-000000000100' and status='VALIDATED';

  v:=api.bp_recommendations_generate('d1000000-0000-0000-0000-000000000001',current_date-29,current_date);
  if v<>2 then raise exception 'R02B_ASSERT: recommendation count %, expected 2',v; end if;

  select id into rid from bp.recommendations
  where product_id='f3900000-0000-0000-0000-000000000100'
    and source_cycle_id='f3900000-0000-0000-0000-000000000130'
    and status='NEW' limit 1;
  if rid is null then raise exception 'R02B_ASSERT: recommendation missing'; end if;

  perform api.bp_recommendation_decide(
    'd1000000-0000-0000-0000-000000000001',rid,'APPROVED','R02B approval test'
  );

  if not exists(select 1 from bp.recommendations where id=rid and status='APPROVED'
                and approved_by='f3900000-0000-0000-0000-000000000001') then
    raise exception 'R02B_ASSERT: recommendation approval not persisted';
  end if;

  select id into assignment_after from bp.product_assignments
  where product_id='f3900000-0000-0000-0000-000000000100' and status='VALIDATED';

  if assignment_before is distinct from assignment_after then
    raise exception 'R02B_ASSERT: recommendation auto-applied assignment';
  end if;
end $$;

do $$
declare v_bad integer;
begin
  select count(*) into v_bad
  from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='api'
    and p.proname in (
      'bp_model_score_policy_get','bp_model_score_policy_set','bp_performance_scores_recalculate',
      'bp_recommendation_rules_get','bp_recommendation_rules_set','bp_recommendations_generate',
      'bp_recommendations_list','bp_recommendation_decide'
    )
    and has_function_privilege('anon',p.oid,'EXECUTE');
  if v_bad<>0 then raise exception 'R02B_ASSERT: anon can execute % modeling/recommendation APIs',v_bad; end if;
end $$;

select 'LEGACY_R02B_MODELING_ROLES_PASS' as result;
rollback;
