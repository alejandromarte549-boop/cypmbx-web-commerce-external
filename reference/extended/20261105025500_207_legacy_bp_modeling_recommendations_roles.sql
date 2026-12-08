-- CYPMBX LEGACY-R02B correction — materialize canonical CYP role profiles when CYP scope exists.
-- Rebuild-from-zero may not have DEV business-unit seeds during migrations; common seed 026 remains authoritative there.

insert into iam.roles(id,code,name,description,scope_type,business_unit_id,is_system,status)
select '4c000000-0000-0000-0000-000000000001','CYP_VENDEDOR','CYP · Vendedor',
       'Seller: P1-P5 direct, quotation workflow and safe stock/price reads.',
       'BUSINESS_UNIT','d1000000-0000-0000-0000-000000000001',true,'ACTIVE'
where exists(select 1 from platform.business_units where id='d1000000-0000-0000-0000-000000000001')
on conflict (id) do update set code=excluded.code,name=excluded.name,description=excluded.description,
scope_type=excluded.scope_type,business_unit_id=excluded.business_unit_id,is_system=true,status='ACTIVE';

insert into iam.roles(id,code,name,description,scope_type,business_unit_id,is_system,status)
select '4c000000-0000-0000-0000-000000000002','CYP_LIDER','CYP · Líder',
       'Leader: seller capabilities plus P6-P8 authorization. No cost/profit/capital visibility.',
       'BUSINESS_UNIT','d1000000-0000-0000-0000-000000000001',true,'ACTIVE'
where exists(select 1 from platform.business_units where id='d1000000-0000-0000-0000-000000000001')
on conflict (id) do update set code=excluded.code,name=excluded.name,description=excluded.description,
scope_type=excluded.scope_type,business_unit_id=excluded.business_unit_id,is_system=true,status='ACTIVE';

insert into iam.roles(id,code,name,description,scope_type,business_unit_id,is_system,status)
select '4c000000-0000-0000-0000-000000000003','CYP_GERENCIA','CYP · Gerencia',
       'Management: P9-P10, BP, cost, procurement, recommendations, reporting and audit.',
       'BUSINESS_UNIT','d1000000-0000-0000-0000-000000000001',true,'ACTIVE'
where exists(select 1 from platform.business_units where id='d1000000-0000-0000-0000-000000000001')
on conflict (id) do update set code=excluded.code,name=excluded.name,description=excluded.description,
scope_type=excluded.scope_type,business_unit_id=excluded.business_unit_id,is_system=true,status='ACTIVE';

insert into iam.roles(id,code,name,description,scope_type,business_unit_id,is_system,status)
select '4c000000-0000-0000-0000-000000000004','CYP_ADMIN','CYP · Admin',
       'CYP administrative control within the CYP business unit.',
       'BUSINESS_UNIT','d1000000-0000-0000-0000-000000000001',true,'ACTIVE'
where exists(select 1 from platform.business_units where id='d1000000-0000-0000-0000-000000000001')
on conflict (id) do update set code=excluded.code,name=excluded.name,description=excluded.description,
scope_type=excluded.scope_type,business_unit_id=excluded.business_unit_id,is_system=true,status='ACTIVE';

insert into iam.role_permissions(id,role_id,permission_id,status,reason)
select md5('cyp_vendedor:'||p.id::text)::uuid,r.id,p.id,'ACTIVE','CYP legacy role matrix F44'
from iam.roles r join iam.permissions p on p.code in (
  'INVENTORY.READ','BP.PRICES.READ','BP.PRICES.SELECT','BP.AUTH.REQUEST',
  'SALES.QUOTATIONS.READ','SALES.QUOTATIONS.CREATE','SALES.QUOTATIONS.EDIT','SALES.QUOTATIONS.ISSUE','SALES.QUOTATIONS.CANCEL'
)
where r.code='CYP_VENDEDOR'
on conflict do nothing;

insert into iam.role_permissions(id,role_id,permission_id,status,reason)
select md5('cyp_lider:'||p.id::text)::uuid,r.id,p.id,'ACTIVE','CYP legacy role matrix F44'
from iam.roles r join iam.permissions p on p.code in (
  'INVENTORY.READ','BP.PRICES.READ','BP.PRICES.SELECT','BP.AUTH.REQUEST','BP.AUTH.LIDER',
  'SALES.QUOTATIONS.READ','SALES.QUOTATIONS.CREATE','SALES.QUOTATIONS.EDIT','SALES.QUOTATIONS.ISSUE','SALES.QUOTATIONS.CANCEL',
  'SALES.ORDERS.READ'
)
where r.code='CYP_LIDER'
on conflict do nothing;

insert into iam.role_permissions(id,role_id,permission_id,status,reason)
select md5('cyp_gerencia:'||p.id::text)::uuid,r.id,p.id,'ACTIVE','CYP legacy role matrix F44'
from iam.roles r join iam.permissions p on (
  p.code like 'BP.%'
  or p.code in ('INVENTORY.READ','INVENTORY.MANAGE','INVENTORY.MOVE','INVENTORY.RESERVE')
  or p.code like 'PROCUREMENT.%'
  or p.code like 'SALES.%'
  or p.code='AUDIT.READ'
)
where r.code='CYP_GERENCIA'
on conflict do nothing;

insert into iam.role_permissions(id,role_id,permission_id,status,reason)
select md5('cyp_admin:'||p.id::text)::uuid,r.id,p.id,'ACTIVE','CYP legacy role matrix F44'
from iam.roles r join iam.permissions p on (
  p.code like 'BP.%'
  or p.code in ('INVENTORY.READ','INVENTORY.MANAGE','INVENTORY.MOVE','INVENTORY.RESERVE')
  or p.code like 'PROCUREMENT.%'
  or p.code like 'SALES.%'
  or p.code='AUDIT.READ'
)
where r.code='CYP_ADMIN'
on conflict do nothing;

-- LEGACY-R02B correction: F29 performance score + F31 recommendation engine.
-- No commercial weights or recommendation thresholds are seeded. Owner configuration is mandatory.

create table if not exists bp.performance_scores(
  id uuid primary key default gen_random_uuid(),
  model_cycle_id uuid not null references bp.model_cycles(id) on delete restrict,
  product_id uuid not null references inventory.products(id) on delete restrict,
  period_start date not null,
  period_end date not null,
  score numeric(7,2) not null check(score>=0 and score<=100),
  components jsonb not null,
  policy_version_no bigint not null,
  policy_snapshot jsonb not null,
  created_at timestamptz not null default now(),
  created_by uuid references iam.users(id) on delete restrict,
  unique(model_cycle_id,policy_version_no)
);
alter table bp.performance_scores enable row level security;
revoke all on table bp.performance_scores from anon,authenticated;

drop trigger if exists bp_performance_scores_immutable on bp.performance_scores;
create trigger bp_performance_scores_immutable
before update or delete on bp.performance_scores
for each row execute function audit.prevent_mutation();

create or replace function bp.model_score_policy(p_business_unit_id uuid)
returns jsonb
language sql
stable
security definer
set search_path=''
as $$
  select coalesce((
    select s.value
    from platform.settings s
    where s.scope_type='BUSINESS_UNIT'
      and s.business_unit_id=p_business_unit_id
      and lower(s.setting_key)=lower('CYP_BP_MODEL_SCORE_POLICY')
      and s.is_active
      and s.effective_from<=now()
      and (s.effective_to is null or s.effective_to>now())
    order by s.version_no desc,s.effective_from desc
    limit 1
  ),'{}'::jsonb)
$$;

create or replace function bp.assert_model_score_policy(p_policy jsonb)
returns void
language plpgsql
immutable
set search_path=''
as $$
declare
  v_item jsonb;
  v_metric text;
  v_direction text;
  v_weight numeric;
  v_sum numeric:=0;
begin
  if p_policy is null or jsonb_typeof(p_policy)<>'object'
     or jsonb_typeof(p_policy->'metrics')<>'array'
     or jsonb_array_length(p_policy->'metrics')=0 then
    raise exception 'BP_MODEL_SCORE_POLICY_INVALID: metrics array required';
  end if;

  for v_item in select value from jsonb_array_elements(p_policy->'metrics')
  loop
    v_metric:=upper(coalesce(v_item->>'metric',''));
    v_direction:=upper(coalesce(v_item->>'direction',''));
    v_weight:=(v_item->>'weight')::numeric;

    if v_metric not in (
      'ROTATION_RATE','VELOCITY','MARGIN_PCT','PROFIT','REVENUE','CONVERSION_RATE',
      'EFFECTIVE_PRICE','PRICE_LEVEL','CAPITAL_IMMOBILIZED','INVENTORY_DAYS',
      'STABILITY','AVAILABILITY','HISTORY_CYCLES'
    ) then
      raise exception 'BP_MODEL_SCORE_POLICY_INVALID: unsupported metric %',v_metric;
    end if;
    if v_direction not in ('HIGHER_BETTER','LOWER_BETTER') then
      raise exception 'BP_MODEL_SCORE_POLICY_INVALID: direction %',v_direction;
    end if;
    if v_weight is null or v_weight<0 then
      raise exception 'BP_MODEL_SCORE_POLICY_INVALID: weight';
    end if;
    v_sum:=v_sum+v_weight;
  end loop;

  if abs(v_sum-1)>0.000001 then
    raise exception 'BP_MODEL_SCORE_POLICY_INVALID: weights must sum to 1';
  end if;
end $$;

create or replace function api.bp_model_score_policy_get(p_business_unit_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path=''
as $$
declare v_policy jsonb;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('BP.MODEL.READ',null,p_business_unit_id,null) then
    raise exception 'PERMISSION_DENIED';
  end if;
  v_policy:=bp.model_score_policy(p_business_unit_id);
  return jsonb_build_object('configured',v_policy<>'{}'::jsonb,'policy',v_policy);
end $$;

create or replace function api.bp_model_score_policy_set(
  p_business_unit_id uuid,
  p_policy jsonb
)
returns bigint
language plpgsql
security definer
set search_path=''
as $$
declare
  v_actor uuid:=auth.uid();
  v_version bigint;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('BP.MODEL.CONFIGURE',null,p_business_unit_id,null) then
    raise exception 'PERMISSION_DENIED';
  end if;
  perform bp.assert_model_score_policy(p_policy);

  select coalesce(max(version_no),0)+1 into v_version
  from platform.settings
  where scope_type='BUSINESS_UNIT'
    and business_unit_id=p_business_unit_id
    and lower(setting_key)=lower('CYP_BP_MODEL_SCORE_POLICY');

  update platform.settings
  set is_active=false,effective_to=now()
  where scope_type='BUSINESS_UNIT'
    and business_unit_id=p_business_unit_id
    and lower(setting_key)=lower('CYP_BP_MODEL_SCORE_POLICY')
    and is_active;

  insert into platform.settings(
    setting_key,scope_type,business_unit_id,value,value_type,description,
    version_no,effective_from,is_active,created_by,metadata
  ) values(
    'CYP_BP_MODEL_SCORE_POLICY','BUSINESS_UNIT',p_business_unit_id,p_policy,'JSON',
    'Owner-configured BP performance score metrics, directions and weights.',
    v_version,now(),true,v_actor,jsonb_build_object('source','LEGACY-R02B-F29')
  );

  perform audit.write_event(
    'SET_BP_MODEL_SCORE_POLICY','BP','MODEL_SCORE_POLICY',p_business_unit_id,
    null,jsonb_build_object('version_no',v_version),null,'WARN'
  );
  return v_version;
end $$;

create or replace function bp.model_metric_value(
  p_cycle bp.model_cycles,
  p_metric text
)
returns numeric
language plpgsql
stable
set search_path=''
as $$
declare
  v_metric text:=upper(p_metric);
  v_period_days numeric:=greatest(1,(p_cycle.period_end-p_cycle.period_start)+1);
  v_stability numeric;
  v_history numeric;
begin
  if v_metric='ROTATION_RATE' then return p_cycle.rotation_rate;
  elsif v_metric='VELOCITY' then return p_cycle.units_sold/v_period_days;
  elsif v_metric='MARGIN_PCT' then return case when p_cycle.revenue>0 then p_cycle.profit/p_cycle.revenue end;
  elsif v_metric='PROFIT' then return p_cycle.profit;
  elsif v_metric='REVENUE' then return p_cycle.revenue;
  elsif v_metric='CONVERSION_RATE' then return p_cycle.conversion_rate;
  elsif v_metric='EFFECTIVE_PRICE' then return p_cycle.average_price;
  elsif v_metric='PRICE_LEVEL' then return p_cycle.average_price_level;
  elsif v_metric='CAPITAL_IMMOBILIZED' then return p_cycle.final_stock*p_cycle.average_cost;
  elsif v_metric='INVENTORY_DAYS' then return p_cycle.inventory_days;
  elsif v_metric='AVAILABILITY' then return p_cycle.available_units;
  elsif v_metric='HISTORY_CYCLES' then
    select count(*)::numeric into v_history
    from bp.model_cycles c
    where c.product_id=p_cycle.product_id and c.status='PUBLISHED'
      and c.period_end<=p_cycle.period_end;
    return v_history;
  elsif v_metric='STABILITY' then
    select stddev_pop(c.rotation_rate) into v_stability
    from bp.model_cycles c
    where c.product_id=p_cycle.product_id and c.status='PUBLISHED'
      and c.period_end<=p_cycle.period_end and c.rotation_rate is not null;
    return v_stability;
  end if;
  return null;
end $$;

create or replace function bp.recalculate_performance_scores(
  p_business_unit_id uuid,
  p_period_start date,
  p_period_end date
)
returns integer
language plpgsql
security definer
set search_path=''
as $$
declare
  v_actor uuid:=iam.current_actor_user_id();
  v_policy jsonb:=bp.model_score_policy(p_business_unit_id);
  v_policy_version bigint;
  v_cycle bp.model_cycles%rowtype;
  v_item jsonb;
  v_metric text;
  v_direction text;
  v_weight numeric;
  v_value numeric;
  v_min numeric;
  v_max numeric;
  v_component numeric;
  v_score numeric;
  v_components jsonb;
  v_count integer:=0;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('BP.MODEL.MANAGE',null,p_business_unit_id,null) then
    raise exception 'PERMISSION_DENIED';
  end if;
  if p_period_start is null or p_period_end is null or p_period_end<p_period_start then
    raise exception 'VALIDATION_ERROR: period';
  end if;
  if v_policy='{}'::jsonb then raise exception 'BP_MODEL_SCORE_POLICY_REQUIRED'; end if;
  perform bp.assert_model_score_policy(v_policy);

  select s.version_no into v_policy_version
  from platform.settings s
  where s.scope_type='BUSINESS_UNIT'
    and s.business_unit_id=p_business_unit_id
    and lower(s.setting_key)=lower('CYP_BP_MODEL_SCORE_POLICY')
    and s.is_active
  order by s.version_no desc
  limit 1;

  for v_cycle in
    select mc.*
    from bp.model_cycles mc
    join inventory.products p on p.id=mc.product_id
    where p.business_unit_id=p_business_unit_id
      and mc.period_start=p_period_start
      and mc.period_end=p_period_end
      and mc.status='PUBLISHED'
    order by mc.product_id
  loop
    if exists(
      select 1 from bp.performance_scores ps
      where ps.model_cycle_id=v_cycle.id and ps.policy_version_no=v_policy_version
    ) then
      continue;
    end if;

    v_score:=0;
    v_components:='{}'::jsonb;
    for v_item in select value from jsonb_array_elements(v_policy->'metrics')
    loop
      v_metric:=upper(v_item->>'metric');
      v_direction:=upper(v_item->>'direction');
      v_weight:=(v_item->>'weight')::numeric;
      v_value:=bp.model_metric_value(v_cycle,v_metric);

      select min(bp.model_metric_value(mc,v_metric)),
             max(bp.model_metric_value(mc,v_metric))
      into v_min,v_max
      from bp.model_cycles mc
      join inventory.products p on p.id=mc.product_id
      where p.business_unit_id=p_business_unit_id
        and mc.period_start=p_period_start
        and mc.period_end=p_period_end
        and mc.status='PUBLISHED'
        and bp.model_metric_value(mc,v_metric) is not null;

      if v_value is null then
        v_component:=0;
      elsif v_min is null or v_max is null then
        v_component:=0;
      elsif v_max=v_min then
        v_component:=50;
      elsif v_direction='HIGHER_BETTER' then
        v_component:=100*(v_value-v_min)/(v_max-v_min);
      else
        v_component:=100*(v_max-v_value)/(v_max-v_min);
      end if;

      v_component:=greatest(0,least(100,v_component));
      v_score:=v_score+(v_component*v_weight);
      v_components:=v_components||jsonb_build_object(
        v_metric,
        jsonb_build_object('value',v_value,'min',v_min,'max',v_max,
          'direction',v_direction,'weight',v_weight,'component_score',round(v_component,2))
      );
    end loop;

    insert into bp.performance_scores(
      model_cycle_id,product_id,period_start,period_end,score,components,
      policy_version_no,policy_snapshot,created_by
    ) values(
      v_cycle.id,v_cycle.product_id,p_period_start,p_period_end,round(v_score,2),v_components,
      v_policy_version,v_policy,v_actor
    );
    v_count:=v_count+1;
  end loop;

  perform audit.write_event(
    'RECALCULATE_BP_PERFORMANCE','BP','PERFORMANCE_SCORE',null,null,
    jsonb_build_object('business_unit_id',p_business_unit_id,'period_start',p_period_start,
      'period_end',p_period_end,'created_scores',v_count,'policy_version_no',v_policy_version),
    null,'INFO'
  );
  return v_count;
end $$;

create or replace function api.bp_performance_scores_recalculate(
  p_business_unit_id uuid,
  p_period_start date,
  p_period_end date
)
returns integer
language plpgsql
security definer
set search_path=''
as $$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  return bp.recalculate_performance_scores(p_business_unit_id,p_period_start,p_period_end);
end $$;

create or replace function bp.recommendation_rules(p_business_unit_id uuid)
returns jsonb
language sql
stable
security definer
set search_path=''
as $$
  select coalesce((
    select s.value
    from platform.settings s
    where s.scope_type='BUSINESS_UNIT'
      and s.business_unit_id=p_business_unit_id
      and lower(s.setting_key)=lower('CYP_BP_RECOMMENDATION_RULES')
      and s.is_active
      and s.effective_from<=now()
      and (s.effective_to is null or s.effective_to>now())
    order by s.version_no desc,s.effective_from desc
    limit 1
  ),'{}'::jsonb)
$$;

create or replace function bp.assert_recommendation_rules(p_policy jsonb)
returns void
language plpgsql
immutable
set search_path=''
as $$
declare
  v_rule jsonb;
  v_condition jsonb;
  v_type text;
  v_field text;
  v_op text;
begin
  if p_policy is null or jsonb_typeof(p_policy)<>'object'
     or jsonb_typeof(p_policy->'rules')<>'array'
     or jsonb_array_length(p_policy->'rules')=0 then
    raise exception 'BP_RECOMMENDATION_RULES_INVALID: rules array required';
  end if;

  for v_rule in select value from jsonb_array_elements(p_policy->'rules')
  loop
    v_type:=upper(coalesce(v_rule->>'recommendation_type',''));
    if v_type not in ('MANTENER_BP','CAMBIAR_BP','SUBIR_PRECIO','BAJAR_PRECIO','REVISAR_ESTRATEGIA') then
      raise exception 'BP_RECOMMENDATION_RULES_INVALID: recommendation type %',v_type;
    end if;
    if coalesce((v_rule->>'priority')::integer,0)<=0 then
      raise exception 'BP_RECOMMENDATION_RULES_INVALID: priority';
    end if;
    if nullif(btrim(coalesce(v_rule->>'reason','')),'') is null then
      raise exception 'BP_RECOMMENDATION_RULES_INVALID: reason';
    end if;
    if jsonb_typeof(v_rule->'conditions')<>'array' or jsonb_array_length(v_rule->'conditions')=0 then
      raise exception 'BP_RECOMMENDATION_RULES_INVALID: conditions';
    end if;
    for v_condition in select value from jsonb_array_elements(v_rule->'conditions')
    loop
      v_field:=upper(coalesce(v_condition->>'field',''));
      v_op:=upper(coalesce(v_condition->>'op',''));
      if v_field not in (
        'PERFORMANCE_SCORE','CONFIDENCE_PCT','ROTATION_RATE','MARGIN_PCT','INVENTORY_DAYS',
        'AVERAGE_PRICE_LEVEL','UNITS_SOLD','REVENUE','PROFIT','PREDICTION_STATUS',
        'CURRENT_BP_CODE','PREDICTED_BP_CODE','PROBABLE_PRICE_LEVEL'
      ) then raise exception 'BP_RECOMMENDATION_RULES_INVALID: field %',v_field; end if;
      if v_op not in ('EQ','NE','GT','GTE','LT','LTE') then
        raise exception 'BP_RECOMMENDATION_RULES_INVALID: op %',v_op;
      end if;
      if not (v_condition ? 'value') then
        raise exception 'BP_RECOMMENDATION_RULES_INVALID: value';
      end if;
    end loop;
  end loop;
end $$;

create or replace function api.bp_recommendation_rules_get(p_business_unit_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path=''
as $$
declare v_policy jsonb;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('BP.RECOMMENDATIONS.READ',null,p_business_unit_id,null) then
    raise exception 'PERMISSION_DENIED';
  end if;
  v_policy:=bp.recommendation_rules(p_business_unit_id);
  return jsonb_build_object('configured',v_policy<>'{}'::jsonb,'policy',v_policy);
end $$;

create or replace function api.bp_recommendation_rules_set(
  p_business_unit_id uuid,
  p_policy jsonb
)
returns bigint
language plpgsql
security definer
set search_path=''
as $$
declare
  v_actor uuid:=auth.uid();
  v_version bigint;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('BP.RECOMMENDATIONS.CONFIGURE',null,p_business_unit_id,null) then
    raise exception 'PERMISSION_DENIED';
  end if;
  perform bp.assert_recommendation_rules(p_policy);

  select coalesce(max(version_no),0)+1 into v_version
  from platform.settings
  where scope_type='BUSINESS_UNIT'
    and business_unit_id=p_business_unit_id
    and lower(setting_key)=lower('CYP_BP_RECOMMENDATION_RULES');

  update platform.settings
  set is_active=false,effective_to=now()
  where scope_type='BUSINESS_UNIT'
    and business_unit_id=p_business_unit_id
    and lower(setting_key)=lower('CYP_BP_RECOMMENDATION_RULES')
    and is_active;

  insert into platform.settings(
    setting_key,scope_type,business_unit_id,value,value_type,description,
    version_no,effective_from,is_active,created_by,metadata
  ) values(
    'CYP_BP_RECOMMENDATION_RULES','BUSINESS_UNIT',p_business_unit_id,p_policy,'JSON',
    'Owner-configured BP recommendation rules. No default thresholds or automatic application.',
    v_version,now(),true,v_actor,jsonb_build_object('source','LEGACY-R02B-F31')
  );

  perform audit.write_event(
    'SET_BP_RECOMMENDATION_RULES','BP','RECOMMENDATION_RULES',p_business_unit_id,
    null,jsonb_build_object('version_no',v_version),null,'WARN'
  );
  return v_version;
end $$;

create or replace function bp.recommendation_condition_matches(
  p_context jsonb,
  p_condition jsonb
)
returns boolean
language plpgsql
immutable
set search_path=''
as $$
declare
  v_field text:=lower(coalesce(p_condition->>'field',''));
  v_op text:=upper(coalesce(p_condition->>'op',''));
  v_actual_text text;
  v_expected_text text:=p_condition->>'value';
  v_actual_num numeric;
  v_expected_num numeric;
begin
  v_actual_text:=p_context->>v_field;
  if v_actual_text is null then return false; end if;

  if upper(coalesce(p_condition->>'field','')) in (
    'PREDICTION_STATUS','CURRENT_BP_CODE','PREDICTED_BP_CODE'
  ) then
    if v_op='EQ' then return v_actual_text=v_expected_text;
    elsif v_op='NE' then return v_actual_text<>v_expected_text;
    else return false;
    end if;
  end if;

  v_actual_num:=v_actual_text::numeric;
  v_expected_num:=v_expected_text::numeric;
  if v_op='EQ' then return v_actual_num=v_expected_num;
  elsif v_op='NE' then return v_actual_num<>v_expected_num;
  elsif v_op='GT' then return v_actual_num>v_expected_num;
  elsif v_op='GTE' then return v_actual_num>=v_expected_num;
  elsif v_op='LT' then return v_actual_num<v_expected_num;
  elsif v_op='LTE' then return v_actual_num<=v_expected_num;
  end if;
  return false;
end $$;

create or replace function bp.generate_recommendations(
  p_business_unit_id uuid,
  p_period_start date,
  p_period_end date
)
returns integer
language plpgsql
security definer
set search_path=''
as $$
declare
  v_actor uuid:=iam.current_actor_user_id();
  v_rules jsonb:=bp.recommendation_rules(p_business_unit_id);
  v_cycle bp.model_cycles%rowtype;
  v_current_bp text;
  v_predict record;
  v_context jsonb;
  v_performance_score numeric;
  v_rule jsonb;
  v_condition jsonb;
  v_matches boolean;
  v_recommended_profile_id uuid;
  v_type text;
  v_reason text;
  v_count integer:=0;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('BP.RECOMMENDATIONS.GENERATE',null,p_business_unit_id,null)
     or not iam.has_permission('BP.MODEL.READ',null,p_business_unit_id,null) then
    raise exception 'PERMISSION_DENIED';
  end if;
  if v_rules='{}'::jsonb then raise exception 'BP_RECOMMENDATION_RULES_REQUIRED'; end if;
  perform bp.assert_recommendation_rules(v_rules);

  for v_cycle in
    select mc.*
    from bp.model_cycles mc
    join inventory.products p on p.id=mc.product_id
    where p.business_unit_id=p_business_unit_id
      and mc.period_start=p_period_start and mc.period_end=p_period_end
      and mc.status='PUBLISHED'
    order by mc.product_id
  loop
    select pr.code into v_current_bp
    from bp.profile_versions pv
    join bp.profiles pr on pr.id=pv.profile_id
    where pv.id=v_cycle.profile_version_id;

    select * into v_predict
    from api.bp_predictive_level1(p_business_unit_id,v_cycle.product_id,1)
    limit 1;

    select ps.score into v_performance_score
    from bp.performance_scores ps
    where ps.model_cycle_id=v_cycle.id
    order by ps.policy_version_no desc,ps.created_at desc
    limit 1;

    v_context:=jsonb_build_object(
      'performance_score',v_performance_score,
      'confidence_pct',coalesce(v_predict.confidence_pct,v_cycle.confidence_pct),
      'rotation_rate',v_cycle.rotation_rate,
      'margin_pct',case when v_cycle.revenue>0 then v_cycle.profit/v_cycle.revenue end,
      'inventory_days',v_cycle.inventory_days,
      'average_price_level',v_cycle.average_price_level,
      'units_sold',v_cycle.units_sold,
      'revenue',v_cycle.revenue,
      'profit',v_cycle.profit,
      'prediction_status',v_predict.prediction_status,
      'current_bp_code',v_current_bp,
      'predicted_bp_code',v_predict.suggested_bp_code,
      'probable_price_level',v_predict.probable_price_level
    );

    for v_rule in
      select value
      from jsonb_array_elements(v_rules->'rules')
      order by (value->>'priority')::integer
    loop
      v_matches:=true;
      for v_condition in select value from jsonb_array_elements(v_rule->'conditions')
      loop
        if not bp.recommendation_condition_matches(v_context,v_condition) then
          v_matches:=false;
          exit;
        end if;
      end loop;

      if v_matches then
        v_type:=upper(v_rule->>'recommendation_type');
        v_reason:=v_rule->>'reason';
        v_recommended_profile_id:=null;

        if upper(coalesce(v_rule->>'recommended_profile_strategy',''))='PREDICTIVE'
           and v_predict.suggested_bp_code is not null then
          select id into v_recommended_profile_id
          from bp.profiles
          where business_unit_id=p_business_unit_id
            and code=v_predict.suggested_bp_code
            and status='ACTIVE'
          limit 1;
        elsif nullif(btrim(coalesce(v_rule->>'recommended_profile_code','')),'') is not null then
          select id into v_recommended_profile_id
          from bp.profiles
          where business_unit_id=p_business_unit_id
            and code=v_rule->>'recommended_profile_code'
            and status='ACTIVE'
          limit 1;
        end if;

        if not exists(
          select 1 from bp.recommendations r
          where r.product_id=v_cycle.product_id
            and r.source_cycle_id=v_cycle.id
            and r.recommendation_type=v_type
            and r.status in ('NEW','APPROVED')
        ) then
          insert into bp.recommendations(
            product_id,current_assignment_id,current_profile_version_id,recommended_profile_id,
            recommendation_type,confidence_pct,reason,source_cycle_id,status,created_by
          )
          select
            v_cycle.product_id,v_cycle.product_assignment_id,v_cycle.profile_version_id,
            v_recommended_profile_id,v_type,coalesce(v_predict.confidence_pct,v_cycle.confidence_pct),
            v_reason,v_cycle.id,'NEW',v_actor;

          v_count:=v_count+1;
          perform audit.write_event(
            'GENERATE_BP_RECOMMENDATION','BP','RECOMMENDATION',null,null,
            jsonb_build_object('product_id',v_cycle.product_id,'source_cycle_id',v_cycle.id,
              'type',v_type,'recommended_profile_id',v_recommended_profile_id,'context',v_context),
            v_reason,'INFO'
          );
        end if;
        exit;
      end if;
    end loop;
  end loop;

  return v_count;
end $$;

create or replace function api.bp_recommendations_generate(
  p_business_unit_id uuid,
  p_period_start date,
  p_period_end date
)
returns integer
language plpgsql
security definer
set search_path=''
as $$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  return bp.generate_recommendations(p_business_unit_id,p_period_start,p_period_end);
end $$;

create or replace function api.bp_recommendations_list(
  p_business_unit_id uuid,
  p_status text default null,
  p_limit integer default 200,
  p_offset integer default 0
)
returns table(
  recommendation_id uuid,
  product_id uuid,
  sku text,
  product_name text,
  recommendation_type text,
  current_bp_code text,
  recommended_bp_code text,
  confidence_pct numeric,
  reason text,
  status text,
  created_at timestamptz,
  decision_reason text
)
language plpgsql
stable
security definer
set search_path=''
as $$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('BP.RECOMMENDATIONS.READ',null,p_business_unit_id,null) then
    raise exception 'PERMISSION_DENIED';
  end if;

  return query
  select
    r.id,p.id,p.sku,p.name,r.recommendation_type,
    cur.code,rec.code,r.confidence_pct,r.reason,r.status,r.created_at,r.decision_reason
  from bp.recommendations r
  join inventory.products p on p.id=r.product_id
  left join bp.profile_versions cpv on cpv.id=r.current_profile_version_id
  left join bp.profiles cur on cur.id=cpv.profile_id
  left join bp.profiles rec on rec.id=r.recommended_profile_id
  where p.business_unit_id=p_business_unit_id
    and (p_status is null or r.status=upper(p_status))
  order by r.created_at desc
  limit greatest(1,least(coalesce(p_limit,200),1000))
  offset greatest(coalesce(p_offset,0),0);
end $$;

create or replace function bp.decide_recommendation(
  p_business_unit_id uuid,
  p_recommendation_id uuid,
  p_decision text,
  p_reason text
)
returns uuid
language plpgsql
security definer
set search_path=''
as $$
declare
  v_actor uuid:=iam.current_actor_user_id();
  v_decision text:=upper(coalesce(p_decision,''));
  v_row bp.recommendations%rowtype;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('BP.RECOMMENDATIONS.DECIDE',null,p_business_unit_id,null) then
    raise exception 'PERMISSION_DENIED';
  end if;
  if v_decision not in ('APPROVED','REJECTED') then
    raise exception 'VALIDATION_ERROR: decision';
  end if;
  if nullif(btrim(coalesce(p_reason,'')),'') is null then
    raise exception 'VALIDATION_ERROR: reason';
  end if;

  select r.* into v_row
  from bp.recommendations r
  join inventory.products p on p.id=r.product_id
  where r.id=p_recommendation_id and p.business_unit_id=p_business_unit_id
  for update;
  if v_row.id is null then raise exception 'RECOMMENDATION_NOT_FOUND'; end if;
  if v_row.status<> 'NEW' then raise exception 'INVALID_STATE'; end if;

  update bp.recommendations
  set status=v_decision,
      approved_by=case when v_decision='APPROVED' then v_actor else approved_by end,
      approved_at=case when v_decision='APPROVED' then now() else approved_at end,
      rejected_by=case when v_decision='REJECTED' then v_actor else rejected_by end,
      rejected_at=case when v_decision='REJECTED' then now() else rejected_at end,
      decision_reason=p_reason
  where id=v_row.id;

  perform audit.write_event(
    'DECIDE_BP_RECOMMENDATION','BP','RECOMMENDATION',v_row.id,
    to_jsonb(v_row),jsonb_build_object('status',v_decision,'decision_reason',p_reason),
    p_reason,'WARN'
  );
  return v_row.id;
end $$;

create or replace function api.bp_recommendation_decide(
  p_business_unit_id uuid,
  p_recommendation_id uuid,
  p_decision text,
  p_reason text
)
returns uuid
language plpgsql
security definer
set search_path=''
as $$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  return bp.decide_recommendation(p_business_unit_id,p_recommendation_id,p_decision,p_reason);
end $$;

revoke all on function bp.model_score_policy(uuid) from public,anon,authenticated;
revoke all on function bp.assert_model_score_policy(jsonb) from public,anon,authenticated;
revoke all on function bp.model_metric_value(bp.model_cycles,text) from public,anon,authenticated;
revoke all on function bp.recalculate_performance_scores(uuid,date,date) from public,anon,authenticated;
revoke all on function bp.recommendation_rules(uuid) from public,anon,authenticated;
revoke all on function bp.assert_recommendation_rules(jsonb) from public,anon,authenticated;
revoke all on function bp.recommendation_condition_matches(jsonb,jsonb) from public,anon,authenticated;
revoke all on function bp.generate_recommendations(uuid,date,date) from public,anon,authenticated;
revoke all on function bp.decide_recommendation(uuid,uuid,text,text) from public,anon,authenticated;

grant execute on function bp.model_score_policy(uuid) to app_api,app_worker;
grant execute on function bp.assert_model_score_policy(jsonb) to app_api,app_worker;
grant execute on function bp.model_metric_value(bp.model_cycles,text) to app_api,app_worker;
grant execute on function bp.recalculate_performance_scores(uuid,date,date) to app_api;
grant execute on function bp.recommendation_rules(uuid) to app_api,app_worker;
grant execute on function bp.assert_recommendation_rules(jsonb) to app_api,app_worker;
grant execute on function bp.recommendation_condition_matches(jsonb,jsonb) to app_api,app_worker;
grant execute on function bp.generate_recommendations(uuid,date,date) to app_api;
grant execute on function bp.decide_recommendation(uuid,uuid,text,text) to app_api;

revoke all on function api.bp_model_score_policy_get(uuid) from public,anon;
revoke all on function api.bp_model_score_policy_set(uuid,jsonb) from public,anon;
revoke all on function api.bp_performance_scores_recalculate(uuid,date,date) from public,anon;
revoke all on function api.bp_recommendation_rules_get(uuid) from public,anon;
revoke all on function api.bp_recommendation_rules_set(uuid,jsonb) from public,anon;
revoke all on function api.bp_recommendations_generate(uuid,date,date) from public,anon;
revoke all on function api.bp_recommendations_list(uuid,text,integer,integer) from public,anon;
revoke all on function api.bp_recommendation_decide(uuid,uuid,text,text) from public,anon;

grant execute on function api.bp_model_score_policy_get(uuid) to authenticated;
grant execute on function api.bp_model_score_policy_set(uuid,jsonb) to authenticated;
grant execute on function api.bp_performance_scores_recalculate(uuid,date,date) to authenticated;
grant execute on function api.bp_recommendation_rules_get(uuid) to authenticated;
grant execute on function api.bp_recommendation_rules_set(uuid,jsonb) to authenticated;
grant execute on function api.bp_recommendations_generate(uuid,date,date) to authenticated;
grant execute on function api.bp_recommendations_list(uuid,text,integer,integer) to authenticated;
grant execute on function api.bp_recommendation_decide(uuid,uuid,text,text) to authenticated;
