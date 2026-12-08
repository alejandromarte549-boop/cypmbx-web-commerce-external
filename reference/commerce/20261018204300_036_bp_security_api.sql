-- CYPMBX FASE 4 — BP / Pricing security, grants and curated read

revoke all on all tables in schema bp from public,anon,authenticated;
revoke all on all sequences in schema bp from public,anon,authenticated;
revoke all on all functions in schema bp from public,anon,authenticated;

do $$ declare r record; begin
  for r in select c.relname table_name from pg_class c join pg_namespace n on n.oid=c.relnamespace where c.relkind='r' and n.nspname='bp'
  loop execute format('alter table bp.%I enable row level security',r.table_name); end loop;
end $$;

-- Backend read surface. Sensitive lifecycle mutations remain command-driven.
grant select on all tables in schema bp to app_api;
grant insert,update on bp.profiles,bp.profile_versions,bp.product_assignments,bp.model_cycles,bp.recommendations to app_api;
grant insert on bp.price_levels,bp.cost_simulations,bp.sales_tracking,bp.supplier_analysis to app_api;
revoke insert,update,delete on bp.price_authorizations from app_api;
revoke delete on all tables in schema bp from app_api;

grant select on bp.price_authorizations to app_worker;

do $$ declare r record; p text; begin
  for r in select c.relname table_name from pg_class c join pg_namespace n on n.oid=c.relnamespace where c.relkind='r' and n.nspname='bp'
  loop p:='app_api_read_bp_'||r.table_name; execute format('create policy %I on bp.%I for select to app_api using (true)',p,r.table_name); end loop;
end $$;

create policy app_api_profiles_insert on bp.profiles for insert to app_api with check (true);
create policy app_api_profiles_update on bp.profiles for update to app_api using (true) with check (true);
create policy app_api_profile_versions_insert on bp.profile_versions for insert to app_api with check (status='DRAFT');
create policy app_api_profile_versions_update on bp.profile_versions for update to app_api using (status='DRAFT') with check (status='DRAFT');
create policy app_api_assignments_insert on bp.product_assignments for insert to app_api with check (true);
create policy app_api_assignments_update on bp.product_assignments for update to app_api using (true) with check (true);
create policy app_api_price_levels_insert on bp.price_levels for insert to app_api with check (true);
create policy app_api_model_cycles_insert on bp.model_cycles for insert to app_api with check (true);
create policy app_api_model_cycles_update on bp.model_cycles for update to app_api using (status<>'PUBLISHED') with check (status<>'PUBLISHED');
create policy app_api_recommendations_insert on bp.recommendations for insert to app_api with check (true);
create policy app_api_recommendations_update on bp.recommendations for update to app_api using (status in ('NEW','APPROVED','REJECTED')) with check (true);
create policy app_api_cost_simulations_insert on bp.cost_simulations for insert to app_api with check (true);
create policy app_api_sales_tracking_insert on bp.sales_tracking for insert to app_api with check (true);
create policy app_api_supplier_analysis_insert on bp.supplier_analysis for insert to app_api with check (true);
create policy app_worker_price_authorizations_read on bp.price_authorizations for select to app_worker using (true);

create or replace function api.bp_product_prices(p_business_unit_id uuid,p_product_id uuid default null,p_limit int default 200)
returns table(
  product_id uuid,product_name text,product_assignment_id uuid,profile_code text,profile_version_no integer,
  price_level integer,final_price numeric,authority_required text,assignment_status text
)
language plpgsql stable security definer set search_path=''
as $$ begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('BP.PRICES.READ',null,p_business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  return query
    select p.id,p.name,pa.id,pr.code,pv.version_no,pl.price_level,pl.final_price,pl.authority_required,pa.status
    from bp.product_assignments pa
    join inventory.products p on p.id=pa.product_id
    join bp.profiles pr on pr.id=pa.profile_id
    join bp.profile_versions pv on pv.id=pa.profile_version_id
    join bp.price_levels pl on pl.product_assignment_id=pa.id and pl.profile_version_id=pv.id
    where p.business_unit_id=p_business_unit_id
      and p.status='ACTIVE'
      and pr.status='ACTIVE'
      and pv.status='PUBLISHED'
      and pa.status in ('TESTING','EVALUATING','VALIDATED')
      and pa.valid_from<=now()
      and (pa.valid_to is null or pa.valid_to>now())
      and (p_product_id is null or p.id=p_product_id)
    order by p.name,pl.price_level
    limit greatest(1,least(p_limit,1000));
end $$;
revoke all on function api.bp_product_prices(uuid,uuid,int) from public,anon;
grant execute on function api.bp_product_prices(uuid,uuid,int) to authenticated;

alter default privileges in schema bp revoke all on tables from public,anon,authenticated;
alter default privileges in schema bp revoke all on functions from public,anon,authenticated;
