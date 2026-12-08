-- CYPMBX FASE 4 — Sales Order security, grants and curated read

revoke all on sales.sales_orders,sales.sales_order_lines from public,anon,authenticated;
revoke all on all functions in schema sales from public,anon,authenticated;

alter table sales.sales_orders enable row level security;
alter table sales.sales_order_lines enable row level security;

grant select on sales.sales_orders,sales.sales_order_lines to app_api;
grant select on sales.sales_orders,sales.sales_order_lines to app_worker;

create policy app_api_read_sales_orders on sales.sales_orders for select to app_api using (true);
create policy app_api_read_sales_order_lines on sales.sales_order_lines for select to app_api using (true);
create policy app_worker_read_sales_orders on sales.sales_orders for select to app_worker using (true);
create policy app_worker_read_sales_order_lines on sales.sales_order_lines for select to app_worker using (true);

-- Command-only writes.
revoke insert,update,delete on sales.sales_orders,sales.sales_order_lines from app_api,app_worker;
grant execute on function sales.create_quotation(uuid,uuid,uuid,text,uuid,uuid) to app_api;
grant execute on function sales.create_quotation_version(uuid,text,text,jsonb,jsonb,jsonb,jsonb,jsonb,text,text) to app_api;
grant execute on function sales.issue_quotation_version(uuid,text) to app_api;
grant execute on function sales.cancel_quotation(uuid,text) to app_api;
grant execute on function sales.requote(uuid) to app_api;
grant execute on function sales.create_order_from_quotation_version(uuid,uuid,text,timestamptz,jsonb,text) to app_api;
grant execute on function sales.confirm_order(uuid) to app_api;
grant execute on function sales.cancel_order(uuid,text) to app_api;
grant execute on function sales.expire_order(uuid,integer) to app_api,app_worker;

create or replace function api.my_sales_orders(p_business_unit_id uuid,p_status text default null,p_limit int default 200)
returns table(
  sales_order_id uuid,order_number text,status text,commercial_mode text,currency_code text,total numeric,
  party_id uuid,seller_profile_id uuid,accepted_quotation_version_id uuid,inventory_reservation_id uuid,
  reservation_expires_at timestamptz,created_at timestamptz
)
language plpgsql stable security definer set search_path=''
as $$ begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('SALES.ORDERS.READ',null,p_business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  return query
    select o.id,o.order_number,o.status,o.commercial_mode,o.currency_code,o.total,o.party_id,o.seller_profile_id,
           o.accepted_quotation_version_id,o.inventory_reservation_id,o.reservation_expires_at,o.created_at
    from sales.sales_orders o
    where o.business_unit_id=p_business_unit_id
      and (p_status is null or o.status=p_status)
    order by o.created_at desc
    limit greatest(1,least(p_limit,1000));
end $$;
revoke all on function api.my_sales_orders(uuid,text,integer) from public,anon;
grant execute on function api.my_sales_orders(uuid,text,integer) to authenticated;

alter default privileges in schema sales revoke all on tables from public,anon,authenticated;
alter default privileges in schema sales revoke all on functions from public,anon,authenticated;
