\set ON_ERROR_STOP on

-- CYPMBX FASE 4 — Inventory assertions

do $$
declare v_count int; v_rls int; v_missing int;
begin
  select count(*) into v_count
  from pg_class c join pg_namespace n on n.oid=c.relnamespace
  where c.relkind='r' and n.nspname='inventory';
  if v_count<>17 then raise exception 'INVENTORY_ASSERT: expected 17 tables, got %',v_count; end if;

  select count(*) into v_rls
  from pg_class c join pg_namespace n on n.oid=c.relnamespace
  where c.relkind='r' and n.nspname='inventory' and c.relrowsecurity;
  if v_rls<>17 then raise exception 'INVENTORY_ASSERT: all Inventory tables must have RLS, got %/17',v_rls; end if;

  select count(*) into v_missing
  from (values
    ('product_categories'),('units_of_measure'),('products'),('warehouses'),('cost_versions'),('lots'),('serials'),('serial_history'),
    ('stock_movements'),('stock_movement_lines'),('stock_balances'),('reservations'),('reservation_lines'),('transfer_orders'),
    ('transfer_order_lines'),('stock_counts'),('stock_count_lines')
  ) x(name)
  where to_regclass('inventory.'||x.name) is null;
  if v_missing<>0 then raise exception 'INVENTORY_ASSERT: missing canonical tables'; end if;
end $$;

do $$ declare v_bad int; begin
  select count(*) into v_bad
  from information_schema.role_table_grants
  where table_schema='inventory' and grantee in ('anon','authenticated','PUBLIC');
  if v_bad<>0 then raise exception 'INVENTORY_ASSERT: browser grants exist on internal Inventory tables'; end if;
end $$;

do $$ declare v_count int; begin
  select count(*) into v_count from iam.permissions where code in ('INVENTORY.READ','INVENTORY.MANAGE','INVENTORY.MOVE','INVENTORY.RESERVE') and status='ACTIVE';
  if v_count<>4 then raise exception 'INVENTORY_ASSERT: Inventory permissions missing'; end if;
end $$;

do $$ declare v_count int; begin
  select count(*) into v_count from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='inventory' and p.proname in (
    'post_movement','reverse_movement','create_reservation','transition_reservation','extend_reservation',
    'create_transfer_order','transition_transfer_order','create_stock_count','record_stock_count_line','transition_stock_count'
  ) and p.prosecdef;
  if v_count<>10 then raise exception 'INVENTORY_ASSERT: command SECURITY DEFINER surface incomplete, got %',v_count; end if;
end $$;

do $$ declare v_count int; begin
  select count(*) into v_count from pg_trigger t join pg_class c on c.oid=t.tgrelid join pg_namespace n on n.oid=c.relnamespace
  where n.nspname='inventory' and not t.tgisinternal and t.tgname in (
    'inventory_cost_versions_immutable','inventory_serial_history_immutable','inventory_movement_lines_immutable',
    'inventory_stock_movements_immutable','inventory_stock_balances_controlled','inventory_serial_product_guard',
    'inventory_lot_product_guard','inventory_movement_line_guard','inventory_reservation_line_guard'
  );
  if v_count<>9 then raise exception 'INVENTORY_ASSERT: integrity trigger set incomplete, got %',v_count; end if;
end $$;

do $$ declare v_count int; begin
  select count(*) into v_count from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='api' and p.proname in ('product_catalog','inventory_availability');
  if v_count<>2 then raise exception 'INVENTORY_ASSERT: curated API functions missing'; end if;
  if has_function_privilege('anon','api.product_catalog(uuid,text,integer)','EXECUTE')
     or has_function_privilege('anon','api.inventory_availability(uuid,uuid,uuid,integer)','EXECUTE') then
    raise exception 'INVENTORY_ASSERT: anon can execute Inventory API';
  end if;
end $$;

do $$ begin
  if not exists(select 1 from pg_constraint where conname='stock_balances_nonnegative' and convalidated) then raise exception 'INVENTORY_ASSERT: nonnegative stock constraint missing'; end if;
  if not exists(select 1 from pg_constraint where conname='stock_balances_reserved' and convalidated) then raise exception 'INVENTORY_ASSERT: reserved<=onhand constraint missing'; end if;
  if not exists(select 1 from pg_constraint where conname='reservations_temporary_expiry' and convalidated) then raise exception 'INVENTORY_ASSERT: temporary reservation expiry guard missing'; end if;
  if not exists(select 1 from pg_constraint where conname='stock_counts_posted_shape' and convalidated) then raise exception 'INVENTORY_ASSERT: stock count posted guard missing'; end if;
end $$;

do $$
declare v_count int;
begin
  if not exists(select 1 from information_schema.columns where table_schema='inventory' and table_name='products' and column_name='critical_stock_qty') then
    raise exception 'INVENTORY_ASSERT: critical stock threshold missing';
  end if;
  if not exists(select 1 from information_schema.columns where table_schema='inventory' and table_name='products' and column_name='min_stock_qty') then
    raise exception 'INVENTORY_ASSERT: minimum stock threshold missing';
  end if;
  if not exists(select 1 from information_schema.columns where table_schema='inventory' and table_name='products' and column_name='max_stock_qty') then
    raise exception 'INVENTORY_ASSERT: maximum stock threshold missing';
  end if;

  select count(*) into v_count
  from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='api'
    and p.proname in (
      'inventory_desktop_product_create_v2',
      'inventory_desktop_product_update_v2',
      'inventory_desktop_product_stock_policy_set',
      'inventory_desktop_low_stock'
    );
  if v_count<>4 then raise exception 'INVENTORY_ASSERT: low-stock curated API surface incomplete, got %',v_count; end if;

  if exists(
    select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='api'
      and p.proname in (
        'inventory_desktop_product_create_v2',
        'inventory_desktop_product_update_v2',
        'inventory_desktop_product_stock_policy_set',
        'inventory_desktop_low_stock'
      )
      and has_function_privilege('anon',p.oid,'EXECUTE')
  ) then raise exception 'INVENTORY_ASSERT: anon can execute low-stock APIs'; end if;
end $$;

select 'INVENTORY_ASSERTIONS_PASS' as result;
