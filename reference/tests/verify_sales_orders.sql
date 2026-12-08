\set ON_ERROR_STOP on

-- CYPMBX FASE 4 — Sales Orders assertions
-- This verifier is scoped to the Sales Order unit and must remain valid as later Sales subdomains add tables.

do $$ declare v_count int; begin
  if to_regclass('sales.sales_orders') is null or to_regclass('sales.sales_order_lines') is null then
    raise exception 'SALES_ORDER_ASSERT: canonical order tables missing';
  end if;
  select count(*) into v_count
  from pg_class c join pg_namespace n on n.oid=c.relnamespace
  where c.relkind='r' and n.nspname='sales'
    and c.relname in ('sales_orders','sales_order_lines')
    and c.relrowsecurity;
  if v_count<>2 then raise exception 'SALES_ORDER_ASSERT: canonical order tables must have RLS, got %/2',v_count; end if;
end $$;

do $$ declare v_bad int; begin
  select count(*) into v_bad from information_schema.role_table_grants where table_schema='sales' and grantee in ('anon','authenticated','PUBLIC');
  if v_bad<>0 then raise exception 'SALES_ORDER_ASSERT: browser grants exist on internal Sales tables'; end if;
end $$;

do $$ declare v_count int; v_links int; begin
  select count(*) into v_count from iam.permissions where code like 'SALES.ORDERS.%' and status='ACTIVE';
  if v_count<>5 then raise exception 'SALES_ORDER_ASSERT: expected 5 active order permissions, got %',v_count; end if;
  select count(*) into v_links from iam.role_permissions rp join iam.permissions p on p.id=rp.permission_id
   where rp.role_id='40000000-0000-0000-0000-000000000001' and rp.status='ACTIVE' and p.code like 'SALES.ORDERS.%';
  if v_links<>5 then raise exception 'SALES_ORDER_ASSERT: Super Admin order permission links incomplete, got %',v_links; end if;
end $$;

do $$ declare v_count int; begin
  select count(*) into v_count from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='sales' and p.proname in ('create_order_from_quotation_version','confirm_order','cancel_order','expire_order') and p.prosecdef;
  if v_count<>4 then raise exception 'SALES_ORDER_ASSERT: SECURITY DEFINER order command surface incomplete, got %',v_count; end if;
end $$;

do $$ declare v_count int; begin
  select count(*) into v_count from pg_trigger t join pg_class c on c.oid=t.tgrelid join pg_namespace n on n.oid=c.relnamespace
  where n.nspname='sales' and not t.tgisinternal and t.tgname in ('sales_orders_transition_guard','sales_order_lines_snapshot_guard');
  if v_count<>2 then raise exception 'SALES_ORDER_ASSERT: order integrity trigger set incomplete, got %',v_count; end if;
end $$;

do $$ begin
  if to_regprocedure('api.my_sales_orders(uuid,text,integer)') is null then raise exception 'SALES_ORDER_ASSERT: curated read api.my_sales_orders missing'; end if;
  if has_function_privilege('anon','api.my_sales_orders(uuid,text,integer)','EXECUTE') then raise exception 'SALES_ORDER_ASSERT: anon must not execute api.my_sales_orders'; end if;
  if not has_function_privilege('authenticated','api.my_sales_orders(uuid,text,integer)','EXECUTE') then raise exception 'SALES_ORDER_ASSERT: authenticated execute missing for api.my_sales_orders'; end if;
end $$;

do $$ begin
  if not exists(select 1 from pg_constraint where conname='sales_orders_bu_number_uq' and convalidated) then raise exception 'SALES_ORDER_ASSERT: order number uniqueness missing'; end if;
  if not exists(select 1 from pg_constraint where conname='sales_orders_bu_idempotency_uq' and convalidated) then raise exception 'SALES_ORDER_ASSERT: order idempotency uniqueness missing'; end if;
  if not exists(select 1 from pg_constraint where conname='sales_order_lines_order_line_uq' and convalidated) then raise exception 'SALES_ORDER_ASSERT: order line uniqueness missing'; end if;
end $$;

do $$ begin
  -- CP_CREDIT remains dependency-gated until the Credit SoR is implemented in its planned phase.
  if not exists(
    select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='sales' and p.proname='confirm_order'
      and pg_get_functiondef(p.oid) like '%CP_CREDIT%'
      and pg_get_functiondef(p.oid) like '%SALES_ORDER_CONFIRMATION_DEPENDENCY_PENDING%'
  ) then raise exception 'SALES_ORDER_ASSERT: CP_CREDIT dependency gate missing'; end if;
end $$;

select 'SALES_ORDER_ASSERTIONS_PASS' as result;
