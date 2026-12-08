-- CYPMBX FASE 4 — Procurement security, grants and curated reads

revoke all on all tables in schema procurement from public,anon,authenticated;
revoke all on all sequences in schema procurement from public,anon,authenticated;
revoke all on all functions in schema procurement from public,anon,authenticated;

do $$ declare r record; begin
  for r in select c.relname table_name from pg_class c join pg_namespace n on n.oid=c.relnamespace where c.relkind='r' and n.nspname='procurement'
  loop execute format('alter table procurement.%I enable row level security',r.table_name); end loop;
end $$;

-- Backend can read Procurement. Direct DML is limited to editable supplier/configuration artifacts.
grant select on all tables in schema procurement to app_api;
grant insert,update on procurement.suppliers,procurement.supplier_products,procurement.supplier_quotations,procurement.supplier_quotation_lines,procurement.supplier_price_tiers,procurement.purchase_recommendations,procurement.sourcing_runs,procurement.sourcing_candidates,procurement.approval_policies,procurement.supplier_incident_types,procurement.supplier_incidents,procurement.supplier_warranty_cases,procurement.consignment_contracts to app_api;
grant insert on procurement.sourcing_allocations,procurement.sourcing_recalculation_passes,procurement.supplier_warranty_events,procurement.supplier_performance_snapshots,procurement.consignment_settlement_items to app_api;
revoke delete on all tables in schema procurement from app_api;
revoke insert,update,delete on procurement.purchase_orders,procurement.purchase_order_lines,procurement.purchase_order_approvals,procurement.goods_receipts,procurement.goods_receipt_lines from app_api;

-- Worker can inspect/transition stale sourcing and recommendations only through controlled functions.
grant select on procurement.purchase_recommendations,procurement.sourcing_runs,procurement.sourcing_candidates,procurement.sourcing_allocations to app_worker;

do $$ declare r record; p text; begin
  for r in select c.relname table_name from pg_class c join pg_namespace n on n.oid=c.relnamespace where c.relkind='r' and n.nspname='procurement'
  loop p:='app_api_read_procurement_'||r.table_name; execute format('create policy %I on procurement.%I for select to app_api using (true)',p,r.table_name); end loop;
end $$;

create policy app_api_suppliers_write on procurement.suppliers for all to app_api using (true) with check (true);
create policy app_api_supplier_products_write on procurement.supplier_products for all to app_api using (true) with check (true);
create policy app_api_supplier_quotations_write on procurement.supplier_quotations for all to app_api using (true) with check (true);
create policy app_api_supplier_quote_lines_write on procurement.supplier_quotation_lines for all to app_api using (true) with check (true);
create policy app_api_supplier_price_tiers_write on procurement.supplier_price_tiers for all to app_api using (true) with check (true);
create policy app_api_purchase_recommendations_write on procurement.purchase_recommendations for all to app_api using (true) with check (true);
create policy app_api_sourcing_runs_write on procurement.sourcing_runs for all to app_api using (true) with check (true);
create policy app_api_sourcing_candidates_write on procurement.sourcing_candidates for all to app_api using (true) with check (true);
create policy app_api_sourcing_allocations_insert on procurement.sourcing_allocations for insert to app_api with check (true);
create policy app_api_sourcing_recalc_insert on procurement.sourcing_recalculation_passes for insert to app_api with check (true);
create policy app_api_approval_policies_write on procurement.approval_policies for all to app_api using (true) with check (true);
create policy app_api_incident_types_write on procurement.supplier_incident_types for all to app_api using (true) with check (true);
create policy app_api_incidents_write on procurement.supplier_incidents for all to app_api using (true) with check (true);
create policy app_api_supplier_warranty_write on procurement.supplier_warranty_cases for all to app_api using (true) with check (true);
create policy app_api_supplier_warranty_events_insert on procurement.supplier_warranty_events for insert to app_api with check (true);
create policy app_api_performance_insert on procurement.supplier_performance_snapshots for insert to app_api with check (true);
create policy app_api_consignment_contracts_write on procurement.consignment_contracts for all to app_api using (true) with check (true);
create policy app_api_consignment_items_insert on procurement.consignment_settlement_items for insert to app_api with check (true);

create policy app_worker_purchase_recommendations_read on procurement.purchase_recommendations for select to app_worker using (true);
create policy app_worker_sourcing_runs_read on procurement.sourcing_runs for select to app_worker using (true);
create policy app_worker_sourcing_candidates_read on procurement.sourcing_candidates for select to app_worker using (true);
create policy app_worker_sourcing_allocations_read on procurement.sourcing_allocations for select to app_worker using (true);

create or replace function api.procurement_open_orders(p_business_unit_id uuid,p_supplier_id uuid default null,p_limit int default 200)
returns table(purchase_order_id uuid,order_number text,supplier_id uuid,supplier_code text,status text,order_date date,expected_date date,currency_code char(3),total numeric,destination_warehouse_id uuid)
language plpgsql stable security definer set search_path=''
as $$ begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('PROCUREMENT.READ',null,p_business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  return query
    select po.id,po.order_number,po.supplier_id,s.supplier_code,po.status,po.order_date,po.expected_date,po.currency_code,po.total,po.destination_warehouse_id
    from procurement.purchase_orders po join procurement.suppliers s on s.id=po.supplier_id
    where po.business_unit_id=p_business_unit_id
      and po.status in ('DRAFT','SUBMITTED','APPROVED','PARTIALLY_RECEIVED','RECEIVED')
      and (p_supplier_id is null or po.supplier_id=p_supplier_id)
    order by po.order_date desc,po.order_number desc
    limit greatest(1,least(p_limit,1000));
end $$;
revoke all on function api.procurement_open_orders(uuid,uuid,int) from public,anon;
grant execute on function api.procurement_open_orders(uuid,uuid,int) to authenticated;

alter default privileges in schema procurement revoke all on tables from public,anon,authenticated;
alter default privileges in schema procurement revoke all on functions from public,anon,authenticated;
