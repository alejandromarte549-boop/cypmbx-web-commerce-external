\set ON_ERROR_STOP on

-- CYPMBX FASE 4 — Procurement assertions

do $$
declare v_count int; v_rls int; v_missing int;
begin
  select count(*) into v_count from pg_class c join pg_namespace n on n.oid=c.relnamespace where c.relkind='r' and n.nspname='procurement';
  if v_count<>23 then raise exception 'PROCUREMENT_ASSERT: expected 23 tables, got %',v_count; end if;
  select count(*) into v_rls from pg_class c join pg_namespace n on n.oid=c.relnamespace where c.relkind='r' and n.nspname='procurement' and c.relrowsecurity;
  if v_rls<>23 then raise exception 'PROCUREMENT_ASSERT: all Procurement tables must have RLS, got %/23',v_rls; end if;
  select count(*) into v_missing from (values
    ('suppliers'),('supplier_products'),('supplier_quotations'),('supplier_quotation_lines'),('supplier_price_tiers'),
    ('purchase_recommendations'),('sourcing_runs'),('sourcing_candidates'),('sourcing_allocations'),('sourcing_recalculation_passes'),
    ('approval_policies'),('purchase_orders'),('purchase_order_lines'),('purchase_order_approvals'),('goods_receipts'),('goods_receipt_lines'),
    ('supplier_incident_types'),('supplier_incidents'),('supplier_warranty_cases'),('supplier_warranty_events'),
    ('supplier_performance_snapshots'),('consignment_contracts'),('consignment_settlement_items')
  ) x(name) where to_regclass('procurement.'||x.name) is null;
  if v_missing<>0 then raise exception 'PROCUREMENT_ASSERT: missing canonical tables'; end if;
end $$;

do $$ declare v_bad int; begin
  select count(*) into v_bad from information_schema.role_table_grants where table_schema='procurement' and grantee in ('anon','authenticated','PUBLIC');
  if v_bad<>0 then raise exception 'PROCUREMENT_ASSERT: browser grants exist on internal Procurement tables'; end if;
end $$;

do $$ declare v_count int; begin
  select count(*) into v_count from iam.permissions where code in ('PROCUREMENT.READ','PROCUREMENT.MANAGE','PROCUREMENT.ORDER','PROCUREMENT.APPROVE','PROCUREMENT.RECEIVE') and status='ACTIVE';
  if v_count<>5 then raise exception 'PROCUREMENT_ASSERT: Procurement permissions missing'; end if;
end $$;

do $$ declare v_count int; begin
  select count(*) into v_count from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='procurement' and p.proname in (
    'create_purchase_order','submit_purchase_order','approve_purchase_order','reject_purchase_order','cancel_purchase_order','close_purchase_order',
    'create_goods_receipt','confirm_goods_receipt','cancel_goods_receipt','reverse_goods_receipt','complete_sourcing_run'
  ) and p.prosecdef;
  if v_count<>11 then raise exception 'PROCUREMENT_ASSERT: command SECURITY DEFINER surface incomplete, got %',v_count; end if;
  if to_regprocedure('procurement.run_legacy_sourcing_cycle(uuid,text,text,date)') is null then raise exception 'PROCUREMENT_ASSERT: F35 sourcing command missing'; end if;
end $$;

do $$ begin
  if not exists(select 1 from pg_constraint where conname='purchase_orders_status' and convalidated) then raise exception 'PROCUREMENT_ASSERT: PO state constraint missing'; end if;
  if not exists(select 1 from pg_constraint where conname='goods_receipts_confirmed_shape' and convalidated) then raise exception 'PROCUREMENT_ASSERT: receipt confirmation guard missing'; end if;
  if not exists(select 1 from pg_constraint where conname='consignment_items_status' and convalidated) then raise exception 'PROCUREMENT_ASSERT: consignment Finance boundary missing'; end if;
  if to_regclass('procurement.credit_obligations') is not null or to_regclass('procurement.credit_payments') is not null then raise exception 'PROCUREMENT_ASSERT: legacy monetary ownership must not exist'; end if;
end $$;

do $$ declare v_count int; begin
  select count(*) into v_count from pg_trigger t join pg_class c on c.oid=t.tgrelid join pg_namespace n on n.oid=c.relnamespace
  where n.nspname='procurement' and not t.tgisinternal and t.tgname in (
    'procurement_po_approvals_immutable','procurement_warranty_events_immutable','procurement_performance_immutable',
    'procurement_sourcing_allocations_immutable','procurement_sourcing_recalc_immutable','procurement_sourcing_candidates_final_guard','procurement_po_lines_state_guard'
  );
  if v_count<>7 then raise exception 'PROCUREMENT_ASSERT: integrity trigger set incomplete, got %',v_count; end if;
end $$;

do $$ begin
  if to_regprocedure('api.procurement_open_orders(uuid,uuid,integer)') is null then raise exception 'PROCUREMENT_ASSERT: curated API function missing'; end if;
  if has_function_privilege('anon','api.procurement_open_orders(uuid,uuid,integer)','EXECUTE') then raise exception 'PROCUREMENT_ASSERT: anon can execute Procurement API'; end if;
  if to_regprocedure('api.procurement_legacy_f35_run(uuid,text,text,date)') is null then raise exception 'PROCUREMENT_ASSERT: F35 API run missing'; end if;
  if to_regprocedure('api.procurement_legacy_f35_status(uuid,integer)') is null then raise exception 'PROCUREMENT_ASSERT: F35 API status missing'; end if;
  if to_regprocedure('api.procurement_legacy_f35_readiness(uuid)') is null then raise exception 'PROCUREMENT_ASSERT: F35 readiness missing'; end if;
  if to_regprocedure('api.procurement_desktop_orders(uuid,text,integer,integer)') is null then raise exception 'PROCUREMENT_ASSERT: Desktop orders API missing'; end if;
  if to_regprocedure('api.procurement_desktop_order_detail(uuid)') is null then raise exception 'PROCUREMENT_ASSERT: Desktop order detail API missing'; end if;
  if to_regprocedure('api.procurement_desktop_order_create(uuid,uuid,uuid,uuid,text,date,date,text,text,text,jsonb,uuid)') is null then raise exception 'PROCUREMENT_ASSERT: Desktop order create API missing'; end if;
  if to_regprocedure('api.procurement_desktop_order_action(uuid,text,text)') is null then raise exception 'PROCUREMENT_ASSERT: Desktop order action API missing'; end if;
  if to_regprocedure('api.procurement_desktop_receipts(uuid,integer,integer)') is null then raise exception 'PROCUREMENT_ASSERT: Desktop receipts API missing'; end if;
  if to_regprocedure('api.procurement_desktop_receipt_create(uuid,text,text,jsonb,text)') is null then raise exception 'PROCUREMENT_ASSERT: Desktop receipt create API missing'; end if;
  if to_regprocedure('api.procurement_desktop_receipt_confirm(uuid,text,text)') is null then raise exception 'PROCUREMENT_ASSERT: Desktop receipt confirm API missing'; end if;
  if has_function_privilege('anon','api.procurement_legacy_f35_run(uuid,text,text,date)','EXECUTE') then raise exception 'PROCUREMENT_ASSERT: anon can execute F35 run'; end if;
end $$;

do $$ begin
  if not exists(select 1 from pg_constraint where conname='sourcing_runs_type' and pg_get_constraintdef(oid) like '%WEEKLY_CONSIGNMENT%' and pg_get_constraintdef(oid) like '%WEEKLY_CREDIT%' and pg_get_constraintdef(oid) like '%NO_SUPPLIER%') then
    raise exception 'PROCUREMENT_ASSERT: F35 sourcing run types missing';
  end if;
end $$;

select 'PROCUREMENT_ASSERTIONS_PASS' as result;
