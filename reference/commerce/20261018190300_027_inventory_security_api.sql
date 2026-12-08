-- CYPMBX FASE 4 — Inventory security, grants and curated reads

revoke all on all tables in schema inventory from public,anon,authenticated;
revoke all on all sequences in schema inventory from public,anon,authenticated;
revoke all on all functions in schema inventory from public,anon,authenticated;

do $$ declare r record; begin
  for r in select c.relname table_name from pg_class c join pg_namespace n on n.oid=c.relnamespace where c.relkind='r' and n.nspname='inventory'
  loop execute format('alter table inventory.%I enable row level security',r.table_name); end loop;
end $$;

-- Backend reads all Inventory data. Direct writes are limited to editable catalogs/masters.
grant select on all tables in schema inventory to app_api;
grant insert,update on inventory.product_categories,inventory.units_of_measure,inventory.products,inventory.warehouses,inventory.lots to app_api;
grant insert on inventory.cost_versions to app_api;
revoke delete on all tables in schema inventory from app_api;
revoke insert,update,delete on inventory.stock_movements,inventory.stock_movement_lines,inventory.stock_balances,inventory.serial_history,inventory.reservations,inventory.reservation_lines from app_api;

-- Serial lifecycle is command-controlled; creation is allowed for receiving/bootstrap flows, mutation is command-controlled.
grant insert on inventory.serials to app_api;
revoke update,delete on inventory.serials from app_api;

-- Transfer/count command surfaces are intentionally read-only until their transition commands are added in this phase.
revoke insert,update,delete on inventory.transfer_orders,inventory.transfer_order_lines,inventory.stock_counts,inventory.stock_count_lines from app_api;

-- Worker only reads reservation state and expires through the command function.
grant select on inventory.reservations,inventory.reservation_lines,inventory.stock_balances,inventory.serials,inventory.products,inventory.warehouses to app_worker;

-- RLS for backend master operations/read paths.
do $$ declare r record; p text; begin
  for r in select c.relname table_name from pg_class c join pg_namespace n on n.oid=c.relnamespace where c.relkind='r' and n.nspname='inventory'
  loop
    p:='app_api_read_inventory_'||r.table_name;
    execute format('create policy %I on inventory.%I for select to app_api using (true)',p,r.table_name);
  end loop;
end $$;

create policy app_api_categories_write on inventory.product_categories for all to app_api using (true) with check (true);
create policy app_api_uom_write on inventory.units_of_measure for all to app_api using (true) with check (true);
create policy app_api_products_write on inventory.products for all to app_api using (true) with check (true);
create policy app_api_warehouses_write on inventory.warehouses for all to app_api using (true) with check (true);
create policy app_api_lots_write on inventory.lots for all to app_api using (true) with check (true);
create policy app_api_cost_versions_insert on inventory.cost_versions for insert to app_api with check (true);
create policy app_api_serials_insert on inventory.serials for insert to app_api with check (true);

create policy app_worker_reservations_read on inventory.reservations for select to app_worker using (true);
create policy app_worker_reservation_lines_read on inventory.reservation_lines for select to app_worker using (true);
create policy app_worker_balances_read on inventory.stock_balances for select to app_worker using (true);
create policy app_worker_serials_read on inventory.serials for select to app_worker using (true);
create policy app_worker_products_read on inventory.products for select to app_worker using (true);
create policy app_worker_warehouses_read on inventory.warehouses for select to app_worker using (true);

-- Curated browser/API reads. These functions enforce IAM permission and never expose internal cost snapshots.
create or replace function api.product_catalog(p_business_unit_id uuid,p_query text default null,p_limit int default 100)
returns table(product_id uuid,sku text,name text,description text,product_type text,category_id uuid,uom_code text,serialized boolean,lot_tracked boolean,status text)
language plpgsql stable security definer set search_path=''
as $$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('INVENTORY.READ',null,p_business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  return query
    select p.id,p.sku,p.name,p.description,p.product_type,p.category_id,u.code,p.serialized,p.lot_tracked,p.status
    from inventory.products p join inventory.units_of_measure u on u.id=p.uom_id
    where p.business_unit_id=p_business_unit_id and p.status='ACTIVE'
      and (p_query is null or btrim(p_query)='' or lower(p.name) like '%'||lower(btrim(p_query))||'%' or lower(p.sku) like '%'||lower(btrim(p_query))||'%')
    order by p.name,p.id limit greatest(1,least(p_limit,500));
end $$;

create or replace function api.inventory_availability(p_business_unit_id uuid,p_product_id uuid default null,p_warehouse_id uuid default null,p_limit int default 200)
returns table(product_id uuid,warehouse_id uuid,on_hand_qty numeric,reserved_qty numeric,available_qty numeric,in_transit_qty numeric,version_no bigint)
language plpgsql stable security definer set search_path=''
as $$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('INVENTORY.READ',null,p_business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  return query
    select b.product_id,b.warehouse_id,b.on_hand_qty,b.reserved_qty,b.on_hand_qty-b.reserved_qty,b.in_transit_qty,b.version_no
    from inventory.stock_balances b
    join inventory.products p on p.id=b.product_id
    join inventory.warehouses w on w.id=b.warehouse_id
    where p.business_unit_id=p_business_unit_id and w.business_unit_id=p_business_unit_id
      and (p_product_id is null or b.product_id=p_product_id)
      and (p_warehouse_id is null or b.warehouse_id=p_warehouse_id)
    order by p.name,w.code limit greatest(1,least(p_limit,1000));
end $$;

revoke all on function api.product_catalog(uuid,text,int) from public,anon;
revoke all on function api.inventory_availability(uuid,uuid,uuid,int) from public,anon;
grant execute on function api.product_catalog(uuid,text,int) to authenticated;
grant execute on function api.inventory_availability(uuid,uuid,uuid,int) to authenticated;

-- Keep new objects from inheriting broad browser access.
alter default privileges in schema inventory revoke all on tables from public,anon,authenticated;
alter default privileges in schema inventory revoke all on functions from public,anon,authenticated;
