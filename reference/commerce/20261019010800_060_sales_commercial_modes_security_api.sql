-- CYPMBX FASE 4 — Sales commercial modes / fulfillment security and curated reads

revoke all on sales.layaway_contracts,sales.layaway_schedule,sales.external_financing_requests,sales.fulfillments,sales.fulfillment_lines from public,anon,authenticated;

alter table sales.layaway_contracts enable row level security;
alter table sales.layaway_schedule enable row level security;
alter table sales.external_financing_requests enable row level security;
alter table sales.fulfillments enable row level security;
alter table sales.fulfillment_lines enable row level security;

grant select on sales.layaway_contracts,sales.layaway_schedule,sales.external_financing_requests,sales.fulfillments,sales.fulfillment_lines to app_api;
grant select on sales.external_financing_requests,sales.fulfillments to app_worker;

create policy app_api_read_layaway_contracts on sales.layaway_contracts for select to app_api using (true);
create policy app_api_read_layaway_schedule on sales.layaway_schedule for select to app_api using (true);
create policy app_api_read_external_financing on sales.external_financing_requests for select to app_api using (true);
create policy app_api_read_fulfillments on sales.fulfillments for select to app_api using (true);
create policy app_api_read_fulfillment_lines on sales.fulfillment_lines for select to app_api using (true);
create policy app_worker_read_external_financing on sales.external_financing_requests for select to app_worker using (true);
create policy app_worker_read_fulfillments on sales.fulfillments for select to app_worker using (true);

revoke insert,update,delete on sales.layaway_contracts,sales.layaway_schedule,sales.external_financing_requests,sales.fulfillments,sales.fulfillment_lines from app_api,app_worker;

grant execute on function sales.create_layaway_contract(uuid,text,numeric,numeric,integer,numeric,integer,text) to app_api;
grant execute on function sales.record_layaway_schedule(uuid,jsonb) to app_api;
grant execute on function sales.activate_layaway_contract(uuid) to app_api;
grant execute on function sales.cancel_layaway_contract(uuid,text) to app_api;
grant execute on function sales.complete_layaway_contract(uuid) to app_api;
grant execute on function sales.submit_external_financing_request(uuid,uuid,numeric,text,text) to app_api;
grant execute on function sales.mark_external_financing_pending(uuid,text,text) to app_api;
grant execute on function sales.record_external_financing_decision(uuid,text,text,numeric,text,text) to app_api;
grant execute on function sales.cancel_external_financing_request(uuid,text) to app_api;
grant execute on function sales.confirm_order(uuid) to app_api;
grant execute on function sales.request_fulfillment(uuid,text,text,uuid,jsonb,text) to app_api;
grant execute on function sales.reserve_fulfillment(uuid) to app_api;
grant execute on function sales.mark_fulfillment_ready(uuid) to app_api;
grant execute on function sales.dispatch_fulfillment(uuid,text) to app_api;
grant execute on function sales.complete_fulfillment(uuid,text) to app_api;
grant execute on function sales.cancel_fulfillment(uuid,text) to app_api;

create or replace function api.my_sales_commercial_modes(p_business_unit_id uuid,p_status text default null,p_limit int default 200)
returns table(
  sales_order_id uuid,order_number text,commercial_mode text,order_status text,party_id uuid,
  layaway_contract_id uuid,layaway_status text,external_financing_request_id uuid,external_financing_status text,created_at timestamptz
)
language plpgsql stable security definer set search_path=''
as $$ begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('SALES.ORDERS.READ',null,p_business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  return query
    select o.id,o.order_number,o.commercial_mode,o.status,o.party_id,l.id,l.status,e.id,e.status,o.created_at
    from sales.sales_orders o
    left join sales.layaway_contracts l on l.id=o.layaway_contract_id
    left join sales.external_financing_requests e on e.id=o.external_financing_request_id
    where o.business_unit_id=p_business_unit_id
      and o.commercial_mode in ('LAYAWAY','EXTERNAL_FINANCING')
      and (p_status is null or o.status=p_status)
    order by o.created_at desc limit greatest(1,least(p_limit,1000));
end $$;
revoke all on function api.my_sales_commercial_modes(uuid,text,integer) from public,anon;
grant execute on function api.my_sales_commercial_modes(uuid,text,integer) to authenticated;

create or replace function api.my_sales_fulfillments(p_business_unit_id uuid,p_status text default null,p_limit int default 200)
returns table(
  fulfillment_id uuid,fulfillment_number text,fulfillment_type text,status text,sales_order_id uuid,order_number text,
  party_id uuid,warehouse_id uuid,inventory_movement_id uuid,requested_at timestamptz,ready_at timestamptz,confirmed_at timestamptz
)
language plpgsql stable security definer set search_path=''
as $$ begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('SALES.FULFILLMENT.READ',null,p_business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  return query
    select f.id,f.fulfillment_number,f.fulfillment_type,f.status,o.id,o.order_number,o.party_id,f.warehouse_id,f.inventory_movement_id,f.requested_at,f.ready_at,f.confirmed_at
    from sales.fulfillments f join sales.sales_orders o on o.id=f.sales_order_id
    where o.business_unit_id=p_business_unit_id and (p_status is null or f.status=p_status)
    order by f.requested_at desc limit greatest(1,least(p_limit,1000));
end $$;
revoke all on function api.my_sales_fulfillments(uuid,text,integer) from public,anon;
grant execute on function api.my_sales_fulfillments(uuid,text,integer) to authenticated;

alter default privileges in schema sales revoke all on tables from public,anon,authenticated;
alter default privileges in schema sales revoke all on functions from public,anon,authenticated;
