-- CYPMBX FASE 4 — Sales commercial modes commands

create or replace function sales.guard_layaway_transition()
returns trigger language plpgsql set search_path=''
as $$ begin
  if new.status=old.status then return new; end if;
  if old.status='DRAFT' and new.status not in ('ACTIVE','CANCELLED') then raise exception 'LAYAWAY_INVALID_STATE'; end if;
  if old.status='ACTIVE' and new.status not in ('COMPLETED','CANCELLED','DEFAULTED') then raise exception 'LAYAWAY_INVALID_STATE'; end if;
  if old.status in ('COMPLETED','CANCELLED','DEFAULTED') then raise exception 'LAYAWAY_INVALID_STATE'; end if;
  return new;
end $$;
create trigger layaway_transition_guard before update of status on sales.layaway_contracts for each row execute function sales.guard_layaway_transition();

create or replace function sales.create_layaway_contract(
  p_sales_order_id uuid,p_contract_number text,p_initial_pct numeric,p_initial_amount numeric,p_term_months integer,
  p_monthly_interest_pct numeric,p_grace_days integer,p_legal_review_version text
) returns uuid language plpgsql security definer set search_path=''
as $$
declare
  o sales.sales_orders%rowtype; r inventory.reservations%rowtype; v_actor uuid:=iam.current_actor_user_id();
  v_id uuid:=gen_random_uuid(); v_reservation uuid; v_lines jsonb; v_monthly_interest numeric(20,4); v_principal numeric(20,4); v_scheduled_interest numeric(20,4); v_total numeric(20,4); v_installment numeric(20,4);
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into o from sales.sales_orders where id=p_sales_order_id for update;
  if o.id is null then raise exception 'NOT_FOUND'; end if;
  if o.commercial_mode<>'LAYAWAY' or o.status not in ('DRAFT','RESERVED') then raise exception 'SALES_ORDER_INVALID_STATE'; end if;
  if not iam.has_permission('SALES.LAYAWAY.MANAGE',o.legal_entity_id,o.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if p_contract_number is null or btrim(p_contract_number)='' or p_term_months<=0 or p_initial_pct<0 or p_initial_pct>1 or p_initial_amount<0 or p_initial_amount>o.total then raise exception 'VALIDATION_ERROR'; end if;
  if coalesce(p_monthly_interest_pct,0)>0 and nullif(btrim(coalesce(p_legal_review_version,'')),'') is null then raise exception 'LAYAWAY_LEGAL_POLICY_REQUIRED'; end if;
  if exists(select 1 from sales.layaway_contracts where sales_order_id=o.id) then select id into v_id from sales.layaway_contracts where sales_order_id=o.id; return v_id; end if;
  if o.inventory_reservation_id is null then raise exception 'SALES_ORDER_RESERVATION_FAILED'; end if;
  select * into r from inventory.reservations where id=o.inventory_reservation_id for update;
  if r.id is null or r.status<>'ACTIVE' then raise exception 'RESERVATION_EXPIRED'; end if;
  select jsonb_agg(jsonb_build_object('line_no',rl.line_no,'product_id',rl.product_id,'warehouse_id',rl.warehouse_id,'lot_id',rl.lot_id,'serial_id',rl.serial_id,'quantity',rl.quantity-rl.consumed_qty) order by rl.line_no)
    into v_lines from inventory.reservation_lines rl where rl.reservation_id=r.id and rl.quantity>rl.consumed_qty;
  if v_lines is null then raise exception 'SALES_ORDER_RESERVATION_FAILED'; end if;
  perform inventory.transition_reservation(r.id,'RELEASE',r.version_no,'convert temporary reservation to layaway contractual reservation');
  v_reservation:=inventory.create_reservation(o.business_unit_id,o.party_id,'LAYAWAY','SALES','LAYAWAY_CONTRACT',v_id,null,'sales:layaway:reservation:'||o.id::text,v_lines);
  v_principal:=greatest(o.total-p_initial_amount,0);
  v_monthly_interest:=round(v_principal*coalesce(p_monthly_interest_pct,0),4);
  v_scheduled_interest:=round(v_monthly_interest*p_term_months,4);
  v_total:=v_principal+v_scheduled_interest;
  v_installment:=case when p_term_months>0 then round(v_total/p_term_months,4) else 0 end;
  insert into sales.layaway_contracts(id,sales_order_id,party_id,inventory_reservation_id,contract_number,status,currency_code,price_total,initial_pct,initial_amount,financed_principal,term_months,monthly_interest_pct,monthly_interest_amount,scheduled_interest,scheduled_total,installment_amount,grace_days,legal_review_version,created_by)
  values(v_id,o.id,o.party_id,v_reservation,p_contract_number,'DRAFT',o.currency_code,o.total,p_initial_pct,p_initial_amount,v_principal,p_term_months,coalesce(p_monthly_interest_pct,0),v_monthly_interest,v_scheduled_interest,v_total,v_installment,coalesce(p_grace_days,0),p_legal_review_version,v_actor);
  update sales.sales_orders set layaway_contract_id=v_id,inventory_reservation_id=v_reservation,updated_at=now(),updated_by=v_actor,version_no=version_no+1 where id=o.id;
  perform audit.write_event('CREATE_LAYAWAY_CONTRACT','SALES','LAYAWAY_CONTRACT',v_id,null,jsonb_build_object('sales_order_id',o.id,'contract_number',p_contract_number),null,'INFO');
  return v_id;
end $$;

create or replace function sales.record_layaway_schedule(p_layaway_contract_id uuid,p_schedule jsonb)
returns integer language plpgsql security definer set search_path=''
as $$
declare c sales.layaway_contracts%rowtype; v_actor uuid:=iam.current_actor_user_id(); x jsonb; v_count int:=0; v_total numeric:=0;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into c from sales.layaway_contracts where id=p_layaway_contract_id for update;
  if c.id is null then raise exception 'NOT_FOUND'; end if;
  if c.status<>'DRAFT' then raise exception 'LAYAWAY_INVALID_STATE'; end if;
  if not iam.has_permission('SALES.LAYAWAY.MANAGE',null,(select business_unit_id from sales.sales_orders where id=c.sales_order_id),null) then raise exception 'PERMISSION_DENIED'; end if;
  if jsonb_typeof(p_schedule)<>'array' or jsonb_array_length(p_schedule)<>c.term_months then raise exception 'VALIDATION_ERROR: schedule'; end if;
  delete from sales.layaway_schedule where layaway_contract_id=c.id;
  for x in select value from jsonb_array_elements(p_schedule) loop
    v_count:=v_count+1;
    insert into sales.layaway_schedule(layaway_contract_id,installment_no,due_date,principal_amount,interest_amount,total_amount,status,created_by)
    values(c.id,(x->>'installment_no')::int,(x->>'due_date')::date,(x->>'principal_amount')::numeric,coalesce((x->>'interest_amount')::numeric,0),(x->>'total_amount')::numeric,'SCHEDULED',v_actor);
    v_total:=v_total+(x->>'total_amount')::numeric;
  end loop;
  if abs(v_total-c.scheduled_total)>0.01 then raise exception 'VALIDATION_ERROR: schedule_total'; end if;
  perform audit.write_event('RECORD_LAYAWAY_SCHEDULE','SALES','LAYAWAY_CONTRACT',c.id,null,jsonb_build_object('installments',v_count,'scheduled_total',v_total),null,'INFO');
  return v_count;
end $$;

create or replace function sales.activate_layaway_contract(p_layaway_contract_id uuid)
returns uuid language plpgsql security definer set search_path=''
as $$
declare c sales.layaway_contracts%rowtype; o sales.sales_orders%rowtype; v_actor uuid:=iam.current_actor_user_id(); v_paid numeric:=0;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into c from sales.layaway_contracts where id=p_layaway_contract_id for update;
  if c.id is null then raise exception 'NOT_FOUND'; end if;
  select * into o from sales.sales_orders where id=c.sales_order_id;
  if not iam.has_permission('SALES.LAYAWAY.MANAGE',o.legal_entity_id,o.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if c.status='ACTIVE' then return c.id; end if;
  if c.status<>'DRAFT' then raise exception 'LAYAWAY_INVALID_STATE'; end if;
  if (select count(*) from sales.layaway_schedule where layaway_contract_id=c.id)<>c.term_months then raise exception 'LAYAWAY_SCHEDULE_REQUIRED'; end if;
  if c.monthly_interest_pct>0 and nullif(btrim(coalesce(c.legal_review_version,'')),'') is null then raise exception 'LAYAWAY_LEGAL_POLICY_REQUIRED'; end if;
  select coalesce(sum(pa.amount_applied),0) into v_paid
  from billing.invoices i join billing.payment_applications pa on pa.invoice_id=i.id and pa.status='APPLIED'
  join billing.payments p on p.id=pa.payment_id and p.status='VERIFIED'
  where i.sales_order_id=o.id and i.status='ISSUED';
  if v_paid<c.initial_amount then raise exception 'LAYAWAY_INITIAL_AMOUNT_REQUIRED'; end if;
  update sales.layaway_contracts set status='ACTIVE',activated_at=now() where id=c.id;
  perform audit.write_event('ACTIVATE_LAYAWAY_CONTRACT','SALES','LAYAWAY_CONTRACT',c.id,jsonb_build_object('status','DRAFT'),jsonb_build_object('status','ACTIVE'),null,'INFO');
  perform sales.emit_event('sales.layaway.activated.v1','LAYAWAY_CONTRACT',c.id,o.business_unit_id,null,jsonb_build_object('layaway_contract_id',c.id,'sales_order_id',o.id));
  return c.id;
end $$;

create or replace function sales.cancel_layaway_contract(p_layaway_contract_id uuid,p_reason text)
returns uuid language plpgsql security definer set search_path=''
as $$
declare c sales.layaway_contracts%rowtype; o sales.sales_orders%rowtype; r inventory.reservations%rowtype; v_actor uuid:=iam.current_actor_user_id(); begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into c from sales.layaway_contracts where id=p_layaway_contract_id for update;
  if c.id is null then raise exception 'NOT_FOUND'; end if;
  select * into o from sales.sales_orders where id=c.sales_order_id;
  if not iam.has_permission('SALES.LAYAWAY.MANAGE',o.legal_entity_id,o.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if c.status='CANCELLED' then return c.id; end if;
  if c.status not in ('DRAFT','ACTIVE') or nullif(btrim(coalesce(p_reason,'')),'') is null then raise exception 'LAYAWAY_INVALID_STATE'; end if;
  update sales.layaway_contracts set status='CANCELLED',cancelled_at=now() where id=c.id;
  update sales.layaway_schedule set status='CANCELLED' where layaway_contract_id=c.id and status in ('SCHEDULED','PARTIALLY_PAID');
  select * into r from inventory.reservations where id=c.inventory_reservation_id for update;
  if r.id is not null and r.status='ACTIVE' then perform inventory.transition_reservation(r.id,'RELEASE',r.version_no,p_reason); end if;
  perform audit.write_event('CANCEL_LAYAWAY_CONTRACT','SALES','LAYAWAY_CONTRACT',c.id,jsonb_build_object('status',c.status),jsonb_build_object('status','CANCELLED'),p_reason,'INFO');
  perform sales.emit_event('sales.layaway.cancelled.v1','LAYAWAY_CONTRACT',c.id,o.business_unit_id,null,jsonb_build_object('layaway_contract_id',c.id,'sales_order_id',o.id));
  return c.id;
end $$;

create or replace function sales.complete_layaway_contract(p_layaway_contract_id uuid)
returns uuid language plpgsql security definer set search_path=''
as $$
declare c sales.layaway_contracts%rowtype; o sales.sales_orders%rowtype; v_actor uuid:=iam.current_actor_user_id(); begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into c from sales.layaway_contracts where id=p_layaway_contract_id for update;
  if c.id is null then raise exception 'NOT_FOUND'; end if;
  select * into o from sales.sales_orders where id=c.sales_order_id;
  if not iam.has_permission('SALES.LAYAWAY.MANAGE',o.legal_entity_id,o.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if c.status='COMPLETED' then return c.id; end if;
  if c.status<>'ACTIVE' or exists(select 1 from sales.layaway_schedule where layaway_contract_id=c.id and status not in ('PAID','CANCELLED')) then raise exception 'LAYAWAY_INVALID_STATE'; end if;
  update sales.layaway_contracts set status='COMPLETED',completed_at=now() where id=c.id;
  perform audit.write_event('COMPLETE_LAYAWAY_CONTRACT','SALES','LAYAWAY_CONTRACT',c.id,jsonb_build_object('status','ACTIVE'),jsonb_build_object('status','COMPLETED'),null,'INFO');
  perform sales.emit_event('sales.layaway.completed.v1','LAYAWAY_CONTRACT',c.id,o.business_unit_id,null,jsonb_build_object('layaway_contract_id',c.id,'sales_order_id',o.id));
  return c.id;
end $$;

create or replace function sales.submit_external_financing_request(
  p_sales_order_id uuid,p_provider_connection_id uuid,p_requested_amount numeric,p_currency_code text,p_idempotency_key text
) returns uuid language plpgsql security definer set search_path=''
as $$
declare o sales.sales_orders%rowtype; v_actor uuid:=iam.current_actor_user_id(); v_id uuid:=gen_random_uuid(); begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into o from sales.sales_orders where id=p_sales_order_id for update;
  if o.id is null then raise exception 'NOT_FOUND'; end if;
  if o.commercial_mode<>'EXTERNAL_FINANCING' or o.status not in ('DRAFT','RESERVED') then raise exception 'SALES_ORDER_INVALID_STATE'; end if;
  if not iam.has_permission('SALES.FINANCING.MANAGE',o.legal_entity_id,o.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if p_requested_amount<=0 or p_requested_amount>o.total or p_currency_code<>o.currency_code or nullif(btrim(coalesce(p_idempotency_key,'')),'') is null then raise exception 'VALIDATION_ERROR'; end if;
  select id into v_id from sales.external_financing_requests where provider_connection_id=p_provider_connection_id and idempotency_key=p_idempotency_key;
  if v_id is not null then return v_id; end if;
  v_id:=gen_random_uuid();
  insert into sales.external_financing_requests(id,sales_order_id,provider_connection_id,status,requested_amount,currency_code,idempotency_key,created_by)
  values(v_id,o.id,p_provider_connection_id,'SUBMITTED',p_requested_amount,p_currency_code,p_idempotency_key,v_actor);
  update sales.sales_orders set external_financing_request_id=v_id,updated_at=now(),updated_by=v_actor,version_no=version_no+1 where id=o.id;
  perform audit.write_event('SUBMIT_EXTERNAL_FINANCING','SALES','EXTERNAL_FINANCING_REQUEST',v_id,null,jsonb_build_object('sales_order_id',o.id,'requested_amount',p_requested_amount),null,'INFO');
  perform sales.emit_event('sales.external_financing.submitted.v1','EXTERNAL_FINANCING_REQUEST',v_id,o.business_unit_id,p_idempotency_key,jsonb_build_object('request_id',v_id,'sales_order_id',o.id,'requested_amount',p_requested_amount));
  return v_id;
end $$;

create or replace function sales.mark_external_financing_pending(p_request_id uuid,p_external_request_id text,p_event_idempotency_key text)
returns uuid language plpgsql security definer set search_path=''
as $$
declare r sales.external_financing_requests%rowtype; o sales.sales_orders%rowtype; v_actor uuid:=iam.current_actor_user_id(); begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into r from sales.external_financing_requests where id=p_request_id for update;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  select * into o from sales.sales_orders where id=r.sales_order_id;
  if not iam.has_permission('SALES.FINANCING.MANAGE',o.legal_entity_id,o.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if r.status='PENDING' then return r.id; end if;
  if r.status<>'SUBMITTED' then raise exception 'EXTERNAL_FINANCING_INVALID_STATE'; end if;
  update sales.external_financing_requests set status='PENDING',external_request_id=coalesce(p_external_request_id,external_request_id) where id=r.id;
  perform audit.write_event('EXTERNAL_FINANCING_PENDING','SALES','EXTERNAL_FINANCING_REQUEST',r.id,jsonb_build_object('status',r.status),jsonb_build_object('status','PENDING'),null,'INFO');
  return r.id;
end $$;

create or replace function sales.record_external_financing_decision(
  p_request_id uuid,p_decision text,p_external_request_id text,p_approved_amount numeric,p_decision_code text,p_event_idempotency_key text
) returns uuid language plpgsql security definer set search_path=''
as $$
declare r sales.external_financing_requests%rowtype; o sales.sales_orders%rowtype; v_actor uuid:=iam.current_actor_user_id(); v_event text; idem events.idempotency_keys%rowtype; begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_decision not in ('APPROVED','REJECTED','ERROR') or nullif(btrim(coalesce(p_event_idempotency_key,'')),'') is null then raise exception 'VALIDATION_ERROR'; end if;
  select * into r from sales.external_financing_requests where id=p_request_id for update;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  select * into o from sales.sales_orders where id=r.sales_order_id;
  if not iam.has_permission('SALES.FINANCING.MANAGE',o.legal_entity_id,o.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  select * into idem from events.idempotency_keys where scope='sales:external_financing_event:'||r.provider_connection_id::text and idempotency_key=p_event_idempotency_key for update;
  if idem.id is not null then return r.id; end if;
  if r.status not in ('SUBMITTED','PENDING') then raise exception 'EXTERNAL_FINANCING_INVALID_STATE'; end if;
  if p_decision='APPROVED' and (p_approved_amount is null or p_approved_amount<=0 or p_approved_amount>r.requested_amount) then raise exception 'VALIDATION_ERROR: approved_amount'; end if;
  insert into events.idempotency_keys(scope,idempotency_key,request_hash,state,actor_user_id,request_id,response_ref,response_status,completed_at)
  values('sales:external_financing_event:'||r.provider_connection_id::text,p_event_idempotency_key,encode(extensions.digest(convert_to(jsonb_build_object('request_id',r.id,'decision',p_decision,'external_request_id',p_external_request_id,'approved_amount',p_approved_amount,'decision_code',p_decision_code)::text,'UTF8'),'sha256'),'hex'),'COMPLETED',v_actor,iam.current_request_id(),r.id::text,200,now());
  update sales.external_financing_requests set status=p_decision,external_request_id=coalesce(p_external_request_id,external_request_id),approved_amount=case when p_decision='APPROVED' then p_approved_amount else approved_amount end,decision_code=p_decision_code,decided_at=now() where id=r.id;
  v_event:=case p_decision when 'APPROVED' then 'sales.external_financing.approved.v1' when 'REJECTED' then 'sales.external_financing.rejected.v1' else 'sales.external_financing.error.v1' end;
  perform audit.write_event('EXTERNAL_FINANCING_'||p_decision,'SALES','EXTERNAL_FINANCING_REQUEST',r.id,jsonb_build_object('status',r.status),jsonb_build_object('status',p_decision,'approved_amount',p_approved_amount,'decision_code',p_decision_code),null,'INFO');
  perform sales.emit_event(v_event,'EXTERNAL_FINANCING_REQUEST',r.id,o.business_unit_id,p_event_idempotency_key,jsonb_build_object('request_id',r.id,'sales_order_id',o.id,'decision',p_decision,'approved_amount',p_approved_amount,'decision_code',p_decision_code));
  return r.id;
end $$;

create or replace function sales.cancel_external_financing_request(p_request_id uuid,p_reason text)
returns uuid language plpgsql security definer set search_path=''
as $$
declare r sales.external_financing_requests%rowtype; o sales.sales_orders%rowtype; v_actor uuid:=iam.current_actor_user_id(); begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into r from sales.external_financing_requests where id=p_request_id for update;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  select * into o from sales.sales_orders where id=r.sales_order_id;
  if not iam.has_permission('SALES.FINANCING.MANAGE',o.legal_entity_id,o.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if r.status='CANCELLED' then return r.id; end if;
  if r.status not in ('SUBMITTED','PENDING') or nullif(btrim(coalesce(p_reason,'')),'') is null then raise exception 'EXTERNAL_FINANCING_INVALID_STATE'; end if;
  update sales.external_financing_requests set status='CANCELLED',decided_at=now(),decision_code='CANCELLED' where id=r.id;
  perform audit.write_event('CANCEL_EXTERNAL_FINANCING','SALES','EXTERNAL_FINANCING_REQUEST',r.id,jsonb_build_object('status',r.status),jsonb_build_object('status','CANCELLED'),p_reason,'INFO');
  return r.id;
end $$;

-- Replace the temporary dependency gate with the mode-specific guards whose SoRs now exist.
create or replace function sales.confirm_order(p_sales_order_id uuid)
returns uuid language plpgsql security definer set search_path=''
as $$
declare o sales.sales_orders%rowtype; r inventory.reservations%rowtype; v_actor uuid:=iam.current_actor_user_id(); v_invoice billing.invoices%rowtype; v_paid numeric:=0; v_ext sales.external_financing_requests%rowtype; v_lay sales.layaway_contracts%rowtype; begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into o from sales.sales_orders where id=p_sales_order_id for update;
  if o.id is null then raise exception 'NOT_FOUND'; end if;
  if o.status='CONFIRMED' then return o.id; end if;
  if o.status<>'RESERVED' then raise exception 'SALES_ORDER_INVALID_STATE'; end if;
  if not iam.has_permission('SALES.ORDERS.CONFIRM',o.legal_entity_id,o.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if o.inventory_reservation_id is not null then select * into r from inventory.reservations where id=o.inventory_reservation_id; if r.id is null or r.status<>'ACTIVE' then raise exception 'RESERVATION_EXPIRED'; end if; end if;
  if o.commercial_mode='CP_CREDIT' then raise exception 'SALES_ORDER_CONFIRMATION_DEPENDENCY_PENDING'; end if;
  if o.commercial_mode in ('CASH','COD','EXTERNAL_FINANCING') then
    select * into v_invoice from billing.invoices where sales_order_id=o.id and status='ISSUED';
    if v_invoice.id is null then raise exception 'BILLING_INVOICE_REQUIRED'; end if;
  end if;
  if o.commercial_mode='CASH' then
    select coalesce(sum(pa.amount_applied),0) into v_paid from billing.payment_applications pa join billing.payments p on p.id=pa.payment_id and p.status='VERIFIED' where pa.invoice_id=v_invoice.id and pa.status='APPLIED';
    if v_paid<v_invoice.total then raise exception 'PAYMENT_NOT_VERIFIED'; end if;
  elsif o.commercial_mode='EXTERNAL_FINANCING' then
    select * into v_ext from sales.external_financing_requests where id=o.external_financing_request_id;
    if v_ext.id is null or v_ext.status<>'APPROVED' then raise exception 'EXTERNAL_FINANCING_NOT_APPROVED'; end if;
  elsif o.commercial_mode='LAYAWAY' then
    select * into v_lay from sales.layaway_contracts where id=o.layaway_contract_id;
    if v_lay.id is null or v_lay.status<>'ACTIVE' then raise exception 'LAYAWAY_NOT_ACTIVE'; end if;
  end if;
  update sales.sales_orders set status='CONFIRMED',processed_at=now(),processed_by=v_actor,updated_at=now(),updated_by=v_actor,version_no=version_no+1 where id=o.id;
  perform audit.write_event('CONFIRM_SALES_ORDER','SALES','SALES_ORDER',o.id,jsonb_build_object('status',o.status),jsonb_build_object('status','CONFIRMED','commercial_mode',o.commercial_mode),null,'INFO');
  perform sales.emit_event('sales.order.confirmed.v1','SALES_ORDER',o.id,o.business_unit_id,null,jsonb_build_object('sales_order_id',o.id,'commercial_mode',o.commercial_mode));
  return o.id;
end $$;

revoke all on function sales.create_layaway_contract(uuid,text,numeric,numeric,integer,numeric,integer,text) from public,anon,authenticated;
revoke all on function sales.record_layaway_schedule(uuid,jsonb) from public,anon,authenticated;
revoke all on function sales.activate_layaway_contract(uuid) from public,anon,authenticated;
revoke all on function sales.cancel_layaway_contract(uuid,text) from public,anon,authenticated;
revoke all on function sales.complete_layaway_contract(uuid) from public,anon,authenticated;
revoke all on function sales.submit_external_financing_request(uuid,uuid,numeric,text,text) from public,anon,authenticated;
revoke all on function sales.mark_external_financing_pending(uuid,text,text) from public,anon,authenticated;
revoke all on function sales.record_external_financing_decision(uuid,text,text,numeric,text,text) from public,anon,authenticated;
revoke all on function sales.cancel_external_financing_request(uuid,text) from public,anon,authenticated;
revoke all on function sales.confirm_order(uuid) from public,anon,authenticated;
