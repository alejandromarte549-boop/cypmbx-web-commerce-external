-- CYPMBX FASE 4 — Payment application security, invoice-balance projection and Sales CASH/COD confirmation bridge

revoke all on all tables in schema billing from public,anon,authenticated;
revoke all on all functions in schema billing from public,anon,authenticated;

alter table billing.payments enable row level security;
alter table billing.payment_tenders enable row level security;
alter table billing.payment_applications enable row level security;
alter table billing.payment_reversals enable row level security;

grant select on billing.payments,billing.payment_tenders,billing.payment_applications,billing.payment_reversals to app_api,app_worker;
create policy app_api_read_billing_payments on billing.payments for select to app_api using (true);
create policy app_api_read_billing_payment_tenders on billing.payment_tenders for select to app_api using (true);
create policy app_api_read_billing_payment_applications on billing.payment_applications for select to app_api using (true);
create policy app_api_read_billing_payment_reversals on billing.payment_reversals for select to app_api using (true);
create policy app_worker_read_billing_payments on billing.payments for select to app_worker using (true);
create policy app_worker_read_billing_payment_tenders on billing.payment_tenders for select to app_worker using (true);
create policy app_worker_read_billing_payment_applications on billing.payment_applications for select to app_worker using (true);
create policy app_worker_read_billing_payment_reversals on billing.payment_reversals for select to app_worker using (true);
revoke insert,update,delete on billing.payments,billing.payment_tenders,billing.payment_applications,billing.payment_reversals from app_api,app_worker;

grant execute on function billing.issue_invoice(uuid,text,uuid,uuid,text) to app_api;
grant execute on function billing.receive_payment(uuid,uuid,text,text,numeric,text,uuid,jsonb,text) to app_api;
grant execute on function billing.verify_payment(uuid,jsonb,text) to app_api;
grant execute on function billing.reject_payment(uuid,text,text) to app_api;
grant execute on function billing.apply_payment(uuid,uuid,numeric,text) to app_api;
grant execute on function billing.reverse_payment(uuid,text,text) to app_api;

create or replace function api.billing_invoice_balances(p_business_unit_id uuid,p_party_id uuid default null,p_limit int default 200)
returns table(invoice_id uuid,invoice_number text,party_id uuid,currency_code text,invoice_total numeric,applied_valid numeric,balance numeric,payment_status text,issued_at timestamptz)
language plpgsql stable security definer set search_path=''
as $$ begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('BILLING.INVOICES.READ',null,p_business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  return query
  select i.id,i.invoice_number,i.party_id,i.currency_code,i.total,
         coalesce(a.applied,0)::numeric,
         greatest(i.total-coalesce(a.applied,0),0)::numeric,
         case when coalesce(a.applied,0)<=0 then 'UNPAID' when coalesce(a.applied,0)<i.total then 'PARTIALLY_PAID' else 'PAID' end::text,
         i.issued_at
    from billing.invoices i
    left join lateral (
      select coalesce(sum(pa.amount_applied),0) applied
      from billing.payment_applications pa
      join billing.payments p on p.id=pa.payment_id and p.status='VERIFIED'
      where pa.invoice_id=i.id and pa.status='APPLIED'
        and not exists(select 1 from billing.payment_applications r where r.status='REVERSED' and r.reversed_by_application_id=pa.id)
    ) a on true
   where i.business_unit_id=p_business_unit_id and i.status='ISSUED'
     and (p_party_id is null or i.party_id=p_party_id)
   order by i.issued_at desc
   limit greatest(1,least(p_limit,1000));
end $$;
revoke all on function api.billing_invoice_balances(uuid,uuid,integer) from public,anon;
grant execute on function api.billing_invoice_balances(uuid,uuid,integer) to authenticated;

create or replace function sales.confirm_order(p_sales_order_id uuid)
returns uuid language plpgsql security definer set search_path=''
as $$
declare
  o sales.sales_orders%rowtype; r inventory.reservations%rowtype; v_actor uuid:=iam.current_actor_user_id();
  v_invoice billing.invoices%rowtype; v_applied numeric;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into o from sales.sales_orders where id=p_sales_order_id for update;
  if o.id is null then raise exception 'NOT_FOUND'; end if;
  if o.status='CONFIRMED' then return o.id; end if;
  if o.status<>'RESERVED' then raise exception 'SALES_ORDER_INVALID_STATE'; end if;
  if not iam.has_permission('SALES.ORDERS.CONFIRM',o.legal_entity_id,o.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if o.inventory_reservation_id is not null then
    select * into r from inventory.reservations where id=o.inventory_reservation_id;
    if r.id is null or r.status<>'ACTIVE' or (r.expires_at is not null and r.expires_at<=now()) then raise exception 'RESERVATION_EXPIRED'; end if;
  end if;

  if o.commercial_mode in ('CASH','COD') then
    select * into v_invoice from billing.invoices where sales_order_id=o.id and status='ISSUED' order by issued_at desc limit 1;
    if v_invoice.id is null then raise exception 'BILLING_INVOICE_REQUIRED'; end if;
    if o.commercial_mode='CASH' then
      select coalesce(sum(pa.amount_applied),0) into v_applied
      from billing.payment_applications pa
      join billing.payments p on p.id=pa.payment_id and p.status='VERIFIED'
      where pa.invoice_id=v_invoice.id and pa.status='APPLIED'
        and not exists(select 1 from billing.payment_applications rr where rr.status='REVERSED' and rr.reversed_by_application_id=pa.id);
      if v_applied<v_invoice.total then raise exception 'PAYMENT_NOT_VERIFIED'; end if;
    end if;
  elsif o.commercial_mode in ('LAYAWAY','EXTERNAL_FINANCING','CP_CREDIT') then
    raise exception 'SALES_ORDER_CONFIRMATION_DEPENDENCY_PENDING';
  else
    raise exception 'SALES_ORDER_INVALID_STATE';
  end if;

  update sales.sales_orders set status='CONFIRMED',processed_at=coalesce(processed_at,now()),processed_by=coalesce(processed_by,v_actor),updated_at=now(),updated_by=v_actor,version_no=version_no+1 where id=o.id;
  perform audit.write_event('CONFIRM_SALES_ORDER','SALES','SALES_ORDER',o.id,null,jsonb_build_object('commercial_mode',o.commercial_mode,'invoice_id',v_invoice.id),null,'INFO');
  perform sales.emit_event('sales.order.confirmed.v1','SALES_ORDER',o.id,o.business_unit_id,null,jsonb_build_object('sales_order_id',o.id,'commercial_mode',o.commercial_mode,'invoice_id',v_invoice.id));
  return o.id;
end $$;
revoke all on function sales.confirm_order(uuid) from public,anon,authenticated;
grant execute on function sales.confirm_order(uuid) to app_api;

alter default privileges in schema billing revoke all on tables from public,anon,authenticated;
alter default privileges in schema billing revoke all on functions from public,anon,authenticated;
