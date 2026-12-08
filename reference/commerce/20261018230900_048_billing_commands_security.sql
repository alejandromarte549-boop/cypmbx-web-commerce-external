-- CYPMBX FASE 4 — Billing/Fiscal commands, immutability, security and curated cashier read

create or replace function billing.emit_event(
  p_event_type text,p_aggregate_type text,p_aggregate_id uuid,p_business_unit_id uuid,p_idempotency_key text,p_payload jsonb
) returns uuid language plpgsql security definer set search_path=''
as $$
declare v_id uuid:=gen_random_uuid(); begin
  insert into events.outbox(id,event_type,schema_version,aggregate_domain,aggregate_type,aggregate_id,business_unit_id,actor_user_id,request_id,correlation_id,idempotency_key,payload)
  values(v_id,p_event_type,1,'BILLING',p_aggregate_type,p_aggregate_id,p_business_unit_id,iam.current_actor_user_id(),iam.current_request_id(),iam.current_correlation_id(),p_idempotency_key,p_payload);
  return v_id;
end $$;
revoke all on function billing.emit_event(text,text,uuid,uuid,text,jsonb) from public,anon,authenticated;

create or replace function billing.guard_invoice_immutable()
returns trigger language plpgsql set search_path=''
as $$ begin
  raise exception 'BILLING_INVOICE_IMMUTABLE';
end $$;
create trigger billing_invoices_immutable before update or delete on billing.invoices for each row execute function billing.guard_invoice_immutable();

create or replace function billing.guard_invoice_line_immutable()
returns trigger language plpgsql set search_path=''
as $$ begin
  raise exception 'BILLING_INVOICE_IMMUTABLE';
end $$;
create trigger billing_invoice_lines_immutable before update or delete on billing.invoice_lines for each row execute function billing.guard_invoice_line_immutable();

create or replace function billing.guard_invoice_serial_link_append_only()
returns trigger language plpgsql set search_path=''
as $$ begin
  raise exception 'BILLING_INVOICE_SERIAL_LINK_APPEND_ONLY';
end $$;
create trigger billing_invoice_serial_links_append_only before update or delete on billing.invoice_serial_links for each row execute function billing.guard_invoice_serial_link_append_only();

create or replace function billing.issue_invoice(
  p_sales_order_id uuid,
  p_invoice_number text,
  p_fiscal_document_type_id uuid,
  p_fiscal_authorization_id uuid,
  p_idempotency_key text
) returns uuid language plpgsql security definer set search_path=''
as $$
declare
  v_actor uuid:=iam.current_actor_user_id();
  o sales.sales_orders%rowtype;
  v_id uuid:=gen_random_uuid();
  v_hash text;
  idem events.idempotency_keys%rowtype;
  v_number text;
  v_doc billing.fiscal_document_types%rowtype;
  v_seq billing.fiscal_sequences%rowtype;
  v_auth billing.fiscal_authorizations%rowtype;
  v_requires_auth boolean:=false;
  v_sub numeric(20,4); v_disc numeric(20,4); v_tax numeric(20,4); v_total numeric(20,4);
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_idempotency_key is null or btrim(p_idempotency_key)='' then raise exception 'IDEMPOTENCY_KEY_REQUIRED'; end if;

  select * into o from sales.sales_orders where id=p_sales_order_id for update;
  if o.id is null then raise exception 'NOT_FOUND'; end if;
  if o.status not in ('RESERVED','CONFIRMED','FULFILLING','COMPLETED') then raise exception 'SALES_ORDER_INVALID_STATE'; end if;
  if not iam.has_permission('BILLING.INVOICES.ISSUE',o.legal_entity_id,o.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if not exists(select 1 from customer.parties p where p.id=o.party_id and p.status='ACTIVE') then raise exception 'BILLING_PARTY_INVALID'; end if;
  if not exists(select 1 from platform.legal_entities le where le.id=o.legal_entity_id and le.status='ACTIVE') then raise exception 'BILLING_LEGAL_ENTITY_INVALID'; end if;
  if not exists(select 1 from platform.currencies c where c.code=o.currency_code and c.active) then raise exception 'BILLING_CURRENCY_INVALID'; end if;

  v_hash:=encode(extensions.digest(convert_to(jsonb_build_object(
    'sales_order_id',p_sales_order_id,'invoice_number',p_invoice_number,
    'fiscal_document_type_id',p_fiscal_document_type_id,'fiscal_authorization_id',p_fiscal_authorization_id
  )::text,'UTF8'),'sha256'),'hex');
  select * into idem from events.idempotency_keys
   where scope='billing:issue_invoice:'||o.business_unit_id::text and idempotency_key=p_idempotency_key for update;
  if idem.id is not null then
    if btrim(idem.request_hash)<>v_hash then raise exception 'IDEMPOTENCY_CONFLICT'; end if;
    if idem.state='COMPLETED' and idem.response_ref is not null then return idem.response_ref::uuid; end if;
    raise exception 'IDEMPOTENCY_IN_PROGRESS';
  end if;
  insert into events.idempotency_keys(scope,idempotency_key,request_hash,state,actor_user_id,request_id)
  values('billing:issue_invoice:'||o.business_unit_id::text,p_idempotency_key,v_hash,'IN_PROGRESS',v_actor,iam.current_request_id());

  if exists(select 1 from billing.invoices i where i.sales_order_id=o.id and i.status='ISSUED') then
    raise exception 'BILLING_INVOICE_ALREADY_ISSUED';
  end if;

  select coalesce(sum(subtotal),0),coalesce(sum(discount_amount),0),coalesce(sum(tax_amount),0),coalesce(sum(total),0)
    into v_sub,v_disc,v_tax,v_total
  from sales.sales_order_lines where sales_order_id=o.id;
  if v_sub<>o.subtotal or v_disc<>o.discount_amount or v_tax<>o.tax_amount or v_total<>o.total then
    raise exception 'BILLING_ORDER_TOTAL_MISMATCH';
  end if;

  if p_fiscal_document_type_id is not null then
    select * into v_doc from billing.fiscal_document_types
     where id=p_fiscal_document_type_id and legal_entity_id=o.legal_entity_id
       and status='ACTIVE' and valid_from<=now() and (valid_to is null or valid_to>now());
    if v_doc.id is null then raise exception 'BILLING_FISCAL_CONFIGURATION_MISSING'; end if;
    v_requires_auth:=coalesce((v_doc.configuration->>'requires_authorization')::boolean,false);

    select * into v_seq from billing.fiscal_sequences
     where legal_entity_id=o.legal_entity_id and fiscal_document_type_id=v_doc.id
       and status='ACTIVE' and valid_from<=now() and (valid_to is null or valid_to>now())
       and next_number>=start_number and (end_number is null or next_number<=end_number)
     order by version_no desc,valid_from desc limit 1 for update;
    if v_seq.id is null then raise exception 'BILLING_FISCAL_CONFIGURATION_MISSING'; end if;

    if v_requires_auth and p_fiscal_authorization_id is null then raise exception 'BILLING_FISCAL_AUTHORIZATION_REQUIRED'; end if;
    if p_fiscal_authorization_id is not null then
      select * into v_auth from billing.fiscal_authorizations where id=p_fiscal_authorization_id for update;
      if v_auth.id is null or v_auth.status<>'AUTHORIZED' or v_auth.expires_at<=now()
         or v_auth.legal_entity_id<>o.legal_entity_id or v_auth.fiscal_document_type_id<>v_doc.id
         or v_auth.party_id<>o.party_id or (v_auth.sales_order_id is not null and v_auth.sales_order_id<>o.id)
         or v_auth.requested_amount<>o.total then
        raise exception 'BILLING_FISCAL_AUTHORIZATION_INVALID';
      end if;
    end if;

    v_number:=coalesce(v_seq.series,'')||coalesce(v_seq.prefix,'')||v_seq.next_number::text;
    update billing.fiscal_sequences
       set next_number=next_number+1,
           status=case when end_number is not null and next_number>=end_number then 'EXHAUSTED' else status end,
           updated_at=now(),updated_by=v_actor
     where id=v_seq.id;
  else
    if p_invoice_number is null or btrim(p_invoice_number)='' then raise exception 'BILLING_INVOICE_NUMBER_REQUIRED'; end if;
    v_number:=btrim(p_invoice_number);
  end if;

  insert into billing.invoices(
    id,legal_entity_id,business_unit_id,sales_order_id,party_id,seller_profile_id,invoice_number,
    fiscal_document_type_id,fiscal_sequence_id,fiscal_authorization_id,status,currency_code,
    subtotal,discount_amount,tax_amount,total,issued_at,issued_by,idempotency_key
  ) values(
    v_id,o.legal_entity_id,o.business_unit_id,o.id,o.party_id,o.seller_profile_id,v_number,
    p_fiscal_document_type_id,v_seq.id,p_fiscal_authorization_id,'ISSUED',o.currency_code,
    o.subtotal,o.discount_amount,o.tax_amount,o.total,now(),v_actor,p_idempotency_key
  );

  insert into billing.invoice_lines(
    invoice_id,line_no,sales_order_line_id,line_type,product_id,description_snapshot,quantity,cost_snapshot,
    bp_assignment_id,bp_profile_version_id,price_level_id,bp_authorization_id,warehouse_snapshot,
    unit_price,discount_amount,tax_rate_snapshot,tax_amount,subtotal,total,created_by
  )
  select v_id,line_no,id,line_type,product_id,description_snapshot,quantity,cost_snapshot,
         bp_assignment_id,bp_profile_version_id,price_level_id,bp_authorization_id,warehouse_id,
         unit_price,discount_amount,tax_rate_snapshot,tax_amount,subtotal,total,v_actor
  from sales.sales_order_lines where sales_order_id=o.id order by line_no;

  if v_auth.id is not null then
    update billing.fiscal_authorizations
       set status='CONSUMED',consumed_at=now(),consumed_by=v_actor,version_no=version_no+1
     where id=v_auth.id;
  end if;

  perform audit.write_event('ISSUE_BILLING_INVOICE','BILLING','INVOICE',v_id,null,
    jsonb_build_object('sales_order_id',o.id,'invoice_number',v_number,'total',o.total,'fiscal_document_type_id',p_fiscal_document_type_id),null,'INFO');
  perform billing.emit_event('billing.invoice.issued.v1','INVOICE',v_id,o.business_unit_id,p_idempotency_key,
    jsonb_build_object('invoice_id',v_id,'sales_order_id',o.id,'invoice_number',v_number,'party_id',o.party_id,'currency_code',o.currency_code,'total',o.total));

  update events.idempotency_keys
     set state='COMPLETED',response_status=201,response_ref=v_id::text,
         response_body=jsonb_build_object('invoice_id',v_id,'invoice_number',v_number),completed_at=now()
   where scope='billing:issue_invoice:'||o.business_unit_id::text and idempotency_key=p_idempotency_key;
  return v_id;
end $$;
revoke all on function billing.issue_invoice(uuid,text,uuid,uuid,text) from public,anon,authenticated;

-- Browser boundary / defense in depth.
revoke all on all tables in schema billing from public,anon,authenticated;
revoke all on all functions in schema billing from public,anon,authenticated;

alter table billing.fiscal_document_types enable row level security;
alter table billing.fiscal_sequences enable row level security;
alter table billing.fiscal_authorizations enable row level security;
alter table billing.invoices enable row level security;
alter table billing.invoice_lines enable row level security;
alter table billing.invoice_serial_links enable row level security;
alter table billing.adjustment_documents enable row level security;

grant select on all tables in schema billing to app_api,app_worker;
create policy app_api_read_billing_fiscal_document_types on billing.fiscal_document_types for select to app_api using (true);
create policy app_api_read_billing_fiscal_sequences on billing.fiscal_sequences for select to app_api using (true);
create policy app_api_read_billing_fiscal_authorizations on billing.fiscal_authorizations for select to app_api using (true);
create policy app_api_read_billing_invoices on billing.invoices for select to app_api using (true);
create policy app_api_read_billing_invoice_lines on billing.invoice_lines for select to app_api using (true);
create policy app_api_read_billing_invoice_serial_links on billing.invoice_serial_links for select to app_api using (true);
create policy app_api_read_billing_adjustment_documents on billing.adjustment_documents for select to app_api using (true);
create policy app_worker_read_billing_fiscal_document_types on billing.fiscal_document_types for select to app_worker using (true);
create policy app_worker_read_billing_fiscal_sequences on billing.fiscal_sequences for select to app_worker using (true);
create policy app_worker_read_billing_fiscal_authorizations on billing.fiscal_authorizations for select to app_worker using (true);
create policy app_worker_read_billing_invoices on billing.invoices for select to app_worker using (true);
create policy app_worker_read_billing_invoice_lines on billing.invoice_lines for select to app_worker using (true);
create policy app_worker_read_billing_invoice_serial_links on billing.invoice_serial_links for select to app_worker using (true);
create policy app_worker_read_billing_adjustment_documents on billing.adjustment_documents for select to app_worker using (true);
revoke insert,update,delete on all tables in schema billing from app_api,app_worker;
grant execute on function billing.issue_invoice(uuid,text,uuid,uuid,text) to app_api;

create or replace function api.cashier_pending_orders(p_business_unit_id uuid,p_limit int default 200)
returns table(sales_order_id uuid,order_number text,commercial_mode text,party_id uuid,currency_code text,total numeric,reservation_expires_at timestamptz,created_at timestamptz)
language plpgsql stable security definer set search_path=''
as $$ begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('BILLING.INVOICES.READ',null,p_business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  return query
    select o.id,o.order_number,o.commercial_mode,o.party_id,o.currency_code,o.total,o.reservation_expires_at,o.created_at
      from sales.sales_orders o
     where o.business_unit_id=p_business_unit_id
       and o.status='RESERVED'
       and o.commercial_mode in ('CASH','COD','LAYAWAY')
       and not exists(select 1 from billing.invoices i where i.sales_order_id=o.id and i.status='ISSUED')
     order by o.created_at
     limit greatest(1,least(p_limit,1000));
end $$;
revoke all on function api.cashier_pending_orders(uuid,integer) from public,anon;
grant execute on function api.cashier_pending_orders(uuid,integer) to authenticated;

alter default privileges in schema billing revoke all on tables from public,anon,authenticated;
alter default privileges in schema billing revoke all on functions from public,anon,authenticated;
