\set ON_ERROR_STOP on

-- CYPMBX F35 legacy closure behavioral suite
-- All fixtures and commands are rolled back. This verifies:
-- F35.35 WEEKLY_CONSIGNMENT
-- F35.36 WEEKLY_CREDIT
-- F35.37 NO_SUPPLIER
-- F35.38 migration readiness rule
-- F35.39 reproducible regression coverage

begin;

insert into auth.users(
  id,aud,role,raw_user_meta_data,is_sso_user,is_anonymous,created_at,updated_at
) values (
  'f3500000-0000-0000-0000-000000000001',
  'authenticated','authenticated',
  '{"display_name":"F35 CI Actor"}'::jsonb,
  false,false,now(),now()
);

insert into iam.memberships(
  id,user_id,scope_type,is_primary,status,valid_from
) values (
  'f3500000-0000-0000-0000-000000000002',
  'f3500000-0000-0000-0000-000000000001',
  'GLOBAL',true,'ACTIVE',now()
);

insert into iam.membership_roles(
  id,membership_id,role_id,status,valid_from,reason
) values (
  'f3500000-0000-0000-0000-000000000003',
  'f3500000-0000-0000-0000-000000000002',
  '40000000-0000-0000-0000-000000000001',
  'ACTIVE',now(),'F35 behavioral suite'
);

select set_config('request.jwt.claim.sub','f3500000-0000-0000-0000-000000000001',true);

do $$
begin
  if auth.uid() <> 'f3500000-0000-0000-0000-000000000001'::uuid then
    raise exception 'F35_ASSERT: auth context not established';
  end if;
  if not iam.has_permission(
    'PROCUREMENT.MANAGE',
    null,
    'd1000000-0000-0000-0000-000000000001'::uuid,
    null
  ) then
    raise exception 'F35_ASSERT: fixture actor lacks PROCUREMENT.MANAGE';
  end if;
  if not exists(select 1 from inventory.units_of_measure where code='UNIT' and status='ACTIVE') then
    raise exception 'F35_ASSERT: UNIT UOM missing';
  end if;
  if not exists(select 1 from platform.currencies where code='DOP') then
    raise exception 'F35_ASSERT: DOP currency missing';
  end if;
end $$;

insert into inventory.products(
  id,business_unit_id,uom_id,sku,name,product_type,serialized,lot_tracked,status,created_by
)
select
  'f3500000-0000-0000-0000-000000000010',
  'd1000000-0000-0000-0000-000000000001',
  u.id,
  'F35-CI-SOURCED',
  'F35 CI Sourced Product',
  'STOCK',false,false,'ACTIVE',
  'f3500000-0000-0000-0000-000000000001'
from inventory.units_of_measure u
where u.code='UNIT' and u.status='ACTIVE'
limit 1;

insert into inventory.products(
  id,business_unit_id,uom_id,sku,name,product_type,serialized,lot_tracked,status,created_by
)
select
  'f3500000-0000-0000-0000-000000000011',
  'd1000000-0000-0000-0000-000000000001',
  u.id,
  'F35-CI-NO-SUPPLIER',
  'F35 CI No Supplier Product',
  'STOCK',false,false,'ACTIVE',
  'f3500000-0000-0000-0000-000000000001'
from inventory.units_of_measure u
where u.code='UNIT' and u.status='ACTIVE'
limit 1;

insert into customer.parties(
  id,party_type,display_name,status,created_by
) values (
  'f3500000-0000-0000-0000-000000000020',
  'ORGANIZATION','F35 CI Supplier','ACTIVE',
  'f3500000-0000-0000-0000-000000000001'
);

insert into procurement.suppliers(
  id,business_unit_id,party_id,supplier_code,status,payment_terms_days,
  default_payment_mode,preferred,risk_flag,created_by
) values (
  'f3500000-0000-0000-0000-000000000021',
  'd1000000-0000-0000-0000-000000000001',
  'f3500000-0000-0000-0000-000000000020',
  'F35-CI-SUP','ACTIVE',30,'CREDIT',true,false,
  'f3500000-0000-0000-0000-000000000001'
);

insert into procurement.supplier_products(
  id,supplier_id,product_id,supplier_sku,status,min_order_qty,order_multiple,
  lead_time_days,availability_status,created_by
) values (
  'f3500000-0000-0000-0000-000000000022',
  'f3500000-0000-0000-0000-000000000021',
  'f3500000-0000-0000-0000-000000000010',
  'F35-SKU','ACTIVE',2,2,4,'AVAILABLE',
  'f3500000-0000-0000-0000-000000000001'
);

insert into procurement.supplier_quotations(
  id,supplier_id,quotation_number,quoted_at,valid_until,currency_code,
  purchase_mode,status,source_type,created_by
) values
(
  'f3500000-0000-0000-0000-000000000030',
  'f3500000-0000-0000-0000-000000000021',
  'F35-CONSIGNMENT',now()-interval '1 day',now()+interval '30 day','DOP',
  'CONSIGNMENT','ACCEPTED','SYSTEM',
  'f3500000-0000-0000-0000-000000000001'
),
(
  'f3500000-0000-0000-0000-000000000031',
  'f3500000-0000-0000-0000-000000000021',
  'F35-CREDIT',now()-interval '1 day',now()+interval '30 day','DOP',
  'CREDIT','ACCEPTED','SYSTEM',
  'f3500000-0000-0000-0000-000000000001'
);

insert into procurement.supplier_quotation_lines(
  id,supplier_quotation_id,line_no,supplier_product_id,product_id,
  unit_cost,min_qty,lead_time_days,availability_status
) values
(
  'f3500000-0000-0000-0000-000000000032',
  'f3500000-0000-0000-0000-000000000030',1,
  'f3500000-0000-0000-0000-000000000022',
  'f3500000-0000-0000-0000-000000000010',
  100,2,4,'AVAILABLE'
),
(
  'f3500000-0000-0000-0000-000000000033',
  'f3500000-0000-0000-0000-000000000031',1,
  'f3500000-0000-0000-0000-000000000022',
  'f3500000-0000-0000-0000-000000000010',
  110,2,5,'AVAILABLE'
);

insert into procurement.purchase_recommendations(
  id,business_unit_id,product_id,recommendation_type,recommended_qty,target_unit_cost,
  status,snapshot_data,source_model_version
) values
(
  'f3500000-0000-0000-0000-000000000040',
  'd1000000-0000-0000-0000-000000000001',
  'f3500000-0000-0000-0000-000000000010',
  'REPLENISH',5,120,'NEW','{"fixture":"F35"}'::jsonb,'F35-CI'
),
(
  'f3500000-0000-0000-0000-000000000041',
  'd1000000-0000-0000-0000-000000000001',
  'f3500000-0000-0000-0000-000000000011',
  'REPLENISH',3,50,'NEW','{"fixture":"F35"}'::jsonb,'F35-CI'
);

select api.procurement_legacy_f35_run(
  'd1000000-0000-0000-0000-000000000001',
  'WEEKLY_CONSIGNMENT',
  'F35-CI-CONSIGNMENT',
  current_date
);

select api.procurement_legacy_f35_run(
  'd1000000-0000-0000-0000-000000000001',
  'WEEKLY_CREDIT',
  'F35-CI-CREDIT',
  current_date
);

select api.procurement_legacy_f35_run(
  'd1000000-0000-0000-0000-000000000001',
  'NO_SUPPLIER',
  'F35-CI-NO-SUPPLIER',
  current_date
);

-- Idempotent replay must return the existing run and never duplicate it.
select api.procurement_legacy_f35_run(
  'd1000000-0000-0000-0000-000000000001',
  'WEEKLY_CONSIGNMENT',
  'F35-CI-CONSIGNMENT',
  current_date
);

do $$
declare
  v_consignment uuid;
  v_credit uuid;
  v_no_supplier uuid;
  v_readiness jsonb;
begin
  select id into v_consignment
  from procurement.sourcing_runs
  where business_unit_id='d1000000-0000-0000-0000-000000000001'
    and idempotency_key='F35-CI-CONSIGNMENT';

  select id into v_credit
  from procurement.sourcing_runs
  where business_unit_id='d1000000-0000-0000-0000-000000000001'
    and idempotency_key='F35-CI-CREDIT';

  select id into v_no_supplier
  from procurement.sourcing_runs
  where business_unit_id='d1000000-0000-0000-0000-000000000001'
    and idempotency_key='F35-CI-NO-SUPPLIER';

  if v_consignment is null or v_credit is null or v_no_supplier is null then
    raise exception 'F35_ASSERT: expected sourcing runs missing';
  end if;

  if (select count(*) from procurement.sourcing_runs
      where business_unit_id='d1000000-0000-0000-0000-000000000001'
        and idempotency_key='F35-CI-CONSIGNMENT') <> 1 then
    raise exception 'F35_ASSERT: idempotent replay duplicated consignment run';
  end if;

  if not exists(
    select 1
    from procurement.sourcing_candidates
    where sourcing_run_id=v_consignment
      and product_id='f3500000-0000-0000-0000-000000000010'
      and purchase_mode='CONSIGNMENT'
      and candidate_rank=1
      and quoted_unit_cost=100
      and suggested_qty=6
  ) then
    raise exception 'F35_ASSERT: F35.35 candidate incorrect';
  end if;

  if not exists(
    select 1
    from procurement.sourcing_allocations
    where sourcing_run_id=v_consignment
      and product_id='f3500000-0000-0000-0000-000000000010'
      and purchase_mode='CONSIGNMENT'
      and allocated_qty=6
      and effective_unit_cost=100
      and total_cost=600
  ) then
    raise exception 'F35_ASSERT: F35.35 allocation incorrect';
  end if;

  if not exists(
    select 1
    from procurement.sourcing_candidates
    where sourcing_run_id=v_credit
      and product_id='f3500000-0000-0000-0000-000000000010'
      and purchase_mode='CREDIT'
      and candidate_rank=1
      and quoted_unit_cost=110
      and suggested_qty=6
  ) then
    raise exception 'F35_ASSERT: F35.36 candidate incorrect';
  end if;

  if not exists(
    select 1
    from procurement.sourcing_allocations
    where sourcing_run_id=v_credit
      and product_id='f3500000-0000-0000-0000-000000000010'
      and purchase_mode='CREDIT'
      and allocated_qty=6
      and effective_unit_cost=110
      and total_cost=660
  ) then
    raise exception 'F35_ASSERT: F35.36 allocation incorrect';
  end if;

  if coalesce((
    select (result_summary->>'no_supplier_recommendations')::int
    from procurement.sourcing_runs
    where id=v_no_supplier
  ),0) < 1 then
    raise exception 'F35_ASSERT: F35.37 did not detect product without supplier';
  end if;

  if exists(
    select 1
    from procurement.purchase_orders
    where source_recommendation_id='f3500000-0000-0000-0000-000000000040'
  ) then
    raise exception 'F35_ASSERT: sourcing must not bypass canonical PO approval';
  end if;

  v_readiness:=api.procurement_legacy_f35_readiness(
    'd1000000-0000-0000-0000-000000000001'
  );

  if coalesce((v_readiness->>'direct_stock_import_allowed')::boolean,true) then
    raise exception 'F35_ASSERT: F35.38 direct stock import must remain forbidden';
  end if;
  if not coalesce((v_readiness->>'stock_must_enter_by_movement')::boolean,false) then
    raise exception 'F35_ASSERT: F35.38 movement rule missing';
  end if;

  if exists(
    select 1
    from procurement.sourcing_runs
    where id in (v_consignment,v_credit,v_no_supplier)
      and status<>'COMPLETED'
  ) then
    raise exception 'F35_ASSERT: sourcing run did not complete';
  end if;
end $$;

select 'PROCUREMENT_F35_BEHAVIOR_PASS' as result;

rollback;
