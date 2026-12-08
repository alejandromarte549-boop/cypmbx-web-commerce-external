-- CYPMBX FASE 4 — Billing Payment commands / idempotency / append-only application semantics

create or replace function billing.guard_payment_update()
returns trigger language plpgsql set search_path=''
as $$ begin
  if tg_op='DELETE' then raise exception 'BILLING_PAYMENT_IMMUTABLE'; end if;
  if new.legal_entity_id<>old.legal_entity_id or new.business_unit_id<>old.business_unit_id
     or new.party_id<>old.party_id or new.payment_number<>old.payment_number
     or new.currency_code<>old.currency_code or new.amount<>old.amount
     or new.received_at<>old.received_at or new.received_by<>old.received_by
     or new.evidence_file_id is distinct from old.evidence_file_id
     or new.source_channel<>old.source_channel or new.idempotency_key<>old.idempotency_key
     or new.created_at<>old.created_at
  then raise exception 'BILLING_PAYMENT_IMMUTABLE'; end if;
  if old.status='RECEIVED' and new.status not in ('VERIFIED','REJECTED') then raise exception 'BILLING_PAYMENT_INVALID_STATE'; end if;
  if old.status='VERIFIED' and new.status<>'REVERSED' then raise exception 'BILLING_PAYMENT_INVALID_STATE'; end if;
  if old.status in ('REJECTED','REVERSED') and new.status<>old.status then raise exception 'BILLING_PAYMENT_INVALID_STATE'; end if;
  return new;
end $$;
create trigger billing_payments_update_guard before update or delete on billing.payments for each row execute function billing.guard_payment_update();

create or replace function billing.guard_payment_tender_update()
returns trigger language plpgsql set search_path=''
as $$ begin
  if tg_op='DELETE' then raise exception 'BILLING_PAYMENT_TENDER_IMMUTABLE'; end if;
  if new.payment_id<>old.payment_id or new.line_no<>old.line_no or new.method<>old.method or new.amount<>old.amount
     or new.external_reference is distinct from old.external_reference
     or new.financial_account_hint is distinct from old.financial_account_hint
     or new.evidence_file_id is distinct from old.evidence_file_id or new.metadata<>old.metadata
  then raise exception 'BILLING_PAYMENT_TENDER_IMMUTABLE'; end if;
  if old.status='RECEIVED' and new.status not in ('VERIFIED','REJECTED') then raise exception 'BILLING_PAYMENT_INVALID_STATE'; end if;
  if old.status='VERIFIED' and new.status<>'REVERSED' then raise exception 'BILLING_PAYMENT_INVALID_STATE'; end if;
  if old.status in ('REJECTED','REVERSED') and new.status<>old.status then raise exception 'BILLING_PAYMENT_INVALID_STATE'; end if;
  return new;
end $$;
create trigger billing_payment_tenders_update_guard before update or delete on billing.payment_tenders for each row execute function billing.guard_payment_tender_update();

create or replace function billing.guard_payment_application_append_only()
returns trigger language plpgsql set search_path=''
as $$ begin raise exception 'BILLING_PAYMENT_APPLICATION_APPEND_ONLY'; end $$;
create trigger billing_payment_applications_append_only before update or delete on billing.payment_applications for each row execute function billing.guard_payment_application_append_only();

create or replace function billing.guard_payment_reversal_append_only()
returns trigger language plpgsql set search_path=''
as $$ begin raise exception 'BILLING_PAYMENT_REVERSAL_APPEND_ONLY'; end $$;
create trigger billing_payment_reversals_append_only before update or delete on billing.payment_reversals for each row execute function billing.guard_payment_reversal_append_only();

create or replace function billing.receive_payment(
  p_business_unit_id uuid,p_party_id uuid,p_payment_number text,p_currency_code text,p_amount numeric,
  p_source_channel text,p_evidence_file_id uuid,p_tenders jsonb,p_idempotency_key text
) returns uuid language plpgsql security definer set search_path=''
as $$
declare
  v_actor uuid:=iam.current_actor_user_id(); v_id uuid:=gen_random_uuid(); v_hash text; v_tender_sum numeric; v_count int;
  bu platform.business_units%rowtype; idem events.idempotency_keys%rowtype;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_idempotency_key is null or btrim(p_idempotency_key)='' then raise exception 'IDEMPOTENCY_KEY_REQUIRED'; end if;
  if p_payment_number is null or btrim(p_payment_number)='' or p_source_channel is null or btrim(p_source_channel)='' then raise exception 'VALIDATION_ERROR'; end if;
  if p_amount is null or p_amount<=0 then raise exception 'VALIDATION_ERROR: amount'; end if;
  if jsonb_typeof(p_tenders)<>'array' or jsonb_array_length(p_tenders)=0 then raise exception 'PAYMENT_TENDER_TOTAL_MISMATCH'; end if;

  select * into bu from platform.business_units where id=p_business_unit_id;
  if bu.id is null or bu.status<>'ACTIVE' or bu.legal_entity_id is null then raise exception 'BILLING_BUSINESS_UNIT_INVALID'; end if;
  if not exists(select 1 from platform.legal_entities le where le.id=bu.legal_entity_id and le.status='ACTIVE') then raise exception 'BILLING_LEGAL_ENTITY_INVALID'; end if;
  if not exists(select 1 from customer.parties p where p.id=p_party_id and p.status='ACTIVE') then raise exception 'BILLING_PARTY_INVALID'; end if;
  if not exists(select 1 from platform.currencies c where c.code=p_currency_code and c.active) then raise exception 'BILLING_CURRENCY_INVALID'; end if;
  if not iam.has_permission('BILLING.PAYMENTS.RECEIVE',bu.legal_entity_id,p_business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;

  select coalesce(sum((x->>'amount')::numeric),0),count(*) into v_tender_sum,v_count from jsonb_array_elements(p_tenders) x;
  if v_count=0 or v_tender_sum<>p_amount then raise exception 'PAYMENT_TENDER_TOTAL_MISMATCH'; end if;
  if exists(select 1 from jsonb_array_elements(p_tenders) x where (x->>'amount')::numeric<=0 or coalesce(x->>'method','') not in ('CASH','BANK_TRANSFER','CARD','DEPOSIT','CHECK','COD','EXTERNAL_FINANCING','OTHER_APPROVED')) then
    raise exception 'VALIDATION_ERROR: tender';
  end if;

  v_hash:=encode(extensions.digest(convert_to(jsonb_build_object('business_unit_id',p_business_unit_id,'party_id',p_party_id,'payment_number',p_payment_number,'currency_code',p_currency_code,'amount',p_amount,'source_channel',p_source_channel,'evidence_file_id',p_evidence_file_id,'tenders',p_tenders)::text,'UTF8'),'sha256'),'hex');
  select * into idem from events.idempotency_keys where scope='billing:receive_payment:'||p_business_unit_id::text and idempotency_key=p_idempotency_key for update;
  if idem.id is not null then
    if btrim(idem.request_hash)<>v_hash then raise exception 'IDEMPOTENCY_CONFLICT'; end if;
    if idem.state='COMPLETED' and idem.response_ref is not null then return idem.response_ref::uuid; end if;
    raise exception 'IDEMPOTENCY_IN_PROGRESS';
  end if;
  insert into events.idempotency_keys(scope,idempotency_key,request_hash,state,actor_user_id,request_id)
  values('billing:receive_payment:'||p_business_unit_id::text,p_idempotency_key,v_hash,'IN_PROGRESS',v_actor,iam.current_request_id());

  insert into billing.payments(id,legal_entity_id,business_unit_id,party_id,payment_number,currency_code,amount,status,received_at,received_by,evidence_file_id,source_channel,idempotency_key)
  values(v_id,bu.legal_entity_id,p_business_unit_id,p_party_id,btrim(p_payment_number),p_currency_code,p_amount,'RECEIVED',now(),v_actor,p_evidence_file_id,btrim(p_source_channel),p_idempotency_key);

  insert into billing.payment_tenders(payment_id,line_no,method,amount,external_reference,financial_account_hint,evidence_file_id,status,metadata)
  select v_id,coalesce(nullif(x->>'line_no','')::int,ord::int),x->>'method',(x->>'amount')::numeric,nullif(x->>'external_reference',''),nullif(x->>'financial_account_hint',''),nullif(x->>'evidence_file_id','')::uuid,'RECEIVED',coalesce(x->'metadata','{}'::jsonb)
  from jsonb_array_elements(p_tenders) with ordinality t(x,ord);

  perform audit.write_event('RECEIVE_BILLING_PAYMENT','BILLING','PAYMENT',v_id,null,jsonb_build_object('payment_number',p_payment_number,'party_id',p_party_id,'currency_code',p_currency_code,'amount',p_amount),null,'INFO');
  perform billing.emit_event('billing.payment.received.v1','PAYMENT',v_id,p_business_unit_id,p_idempotency_key,jsonb_build_object('payment_id',v_id,'payment_number',p_payment_number,'party_id',p_party_id,'currency_code',p_currency_code,'amount',p_amount));
  update events.idempotency_keys set state='COMPLETED',response_status=201,response_ref=v_id::text,response_body=jsonb_build_object('payment_id',v_id),completed_at=now()
   where scope='billing:receive_payment:'||p_business_unit_id::text and idempotency_key=p_idempotency_key;
  return v_id;
end $$;

create or replace function billing.apply_payment(
  p_payment_id uuid,p_invoice_id uuid,p_amount numeric,p_idempotency_key text
) returns uuid language plpgsql security definer set search_path=''
as $$
declare
  v_actor uuid:=iam.current_actor_user_id(); p billing.payments%rowtype; i billing.invoices%rowtype;
  v_id uuid:=gen_random_uuid(); v_hash text; idem events.idempotency_keys%rowtype; v_payment_applied numeric; v_invoice_applied numeric;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_idempotency_key is null or btrim(p_idempotency_key)='' then raise exception 'IDEMPOTENCY_KEY_REQUIRED'; end if;
  if p_amount is null or p_amount<=0 then raise exception 'VALIDATION_ERROR: amount'; end if;
  select * into p from billing.payments where id=p_payment_id for update;
  if p.id is null then raise exception 'NOT_FOUND'; end if;
  if p.status<>'VERIFIED' then raise exception 'PAYMENT_NOT_VERIFIED'; end if;
  if not iam.has_permission('BILLING.PAYMENTS.APPLY',p.legal_entity_id,p.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  select * into i from billing.invoices where id=p_invoice_id for update;
  if i.id is null or i.status<>'ISSUED' then raise exception 'NOT_FOUND'; end if;
  if i.legal_entity_id<>p.legal_entity_id or i.business_unit_id<>p.business_unit_id or i.party_id<>p.party_id or i.currency_code<>p.currency_code then raise exception 'PAYMENT_APPLICATION_EXCEEDS_BALANCE'; end if;

  v_hash:=encode(extensions.digest(convert_to(jsonb_build_object('payment_id',p_payment_id,'invoice_id',p_invoice_id,'amount',p_amount)::text,'UTF8'),'sha256'),'hex');
  select * into idem from events.idempotency_keys where scope='billing:apply_payment:'||p.business_unit_id::text and idempotency_key=p_idempotency_key for update;
  if idem.id is not null then
    if btrim(idem.request_hash)<>v_hash then raise exception 'IDEMPOTENCY_CONFLICT'; end if;
    if idem.state='COMPLETED' and idem.response_ref is not null then return idem.response_ref::uuid; end if;
    raise exception 'IDEMPOTENCY_IN_PROGRESS';
  end if;
  insert into events.idempotency_keys(scope,idempotency_key,request_hash,state,actor_user_id,request_id)
  values('billing:apply_payment:'||p.business_unit_id::text,p_idempotency_key,v_hash,'IN_PROGRESS',v_actor,iam.current_request_id());

  select coalesce(sum(a.amount_applied),0) into v_payment_applied from billing.payment_applications a
   where a.payment_id=p.id and a.status='APPLIED' and not exists(select 1 from billing.payment_applications r where r.status='REVERSED' and r.reversed_by_application_id=a.id);
  select coalesce(sum(a.amount_applied),0) into v_invoice_applied from billing.payment_applications a
   where a.invoice_id=i.id and a.status='APPLIED' and not exists(select 1 from billing.payment_applications r where r.status='REVERSED' and r.reversed_by_application_id=a.id);
  if v_payment_applied+p_amount>p.amount or v_invoice_applied+p_amount>i.total then raise exception 'PAYMENT_APPLICATION_EXCEEDS_BALANCE'; end if;

  insert into billing.payment_applications(id,payment_id,invoice_id,amount_applied,applied_at,applied_by,status,idempotency_key)
  values(v_id,p.id,i.id,p_amount,now(),v_actor,'APPLIED',p_idempotency_key);
  perform audit.write_event('APPLY_BILLING_PAYMENT','BILLING','PAYMENT_APPLICATION',v_id,null,jsonb_build_object('payment_id',p.id,'invoice_id',i.id,'amount',p_amount),null,'INFO');
  perform billing.emit_event('billing.payment.applied.v1','PAYMENT',p.id,p.business_unit_id,p_idempotency_key,jsonb_build_object('payment_id',p.id,'application_id',v_id,'invoice_id',i.id,'amount_applied',p_amount));
  update events.idempotency_keys set state='COMPLETED',response_status=201,response_ref=v_id::text,response_body=jsonb_build_object('application_id',v_id),completed_at=now()
   where scope='billing:apply_payment:'||p.business_unit_id::text and idempotency_key=p_idempotency_key;
  return v_id;
end $$;

create or replace function billing.verify_payment(
  p_payment_id uuid,p_applications jsonb,p_idempotency_key text
) returns uuid language plpgsql security definer set search_path=''
as $$
declare
  v_actor uuid:=iam.current_actor_user_id(); p billing.payments%rowtype; i billing.invoices%rowtype; idem events.idempotency_keys%rowtype;
  v_hash text; v_tender_sum numeric; v_payment_applied numeric:=0; v_invoice_applied numeric; x jsonb; v_amount numeric; v_invoice_id uuid; v_app_id uuid;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_idempotency_key is null or btrim(p_idempotency_key)='' then raise exception 'IDEMPOTENCY_KEY_REQUIRED'; end if;
  if p_applications is null then p_applications:='[]'::jsonb; end if;
  if jsonb_typeof(p_applications)<>'array' then raise exception 'VALIDATION_ERROR: applications'; end if;
  select * into p from billing.payments where id=p_payment_id for update;
  if p.id is null then raise exception 'NOT_FOUND'; end if;
  if not iam.has_permission('BILLING.PAYMENTS.VERIFY',p.legal_entity_id,p.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;

  v_hash:=encode(extensions.digest(convert_to(jsonb_build_object('payment_id',p_payment_id,'applications',p_applications)::text,'UTF8'),'sha256'),'hex');
  select * into idem from events.idempotency_keys where scope='billing:verify_payment:'||p.business_unit_id::text and idempotency_key=p_idempotency_key for update;
  if idem.id is not null then
    if btrim(idem.request_hash)<>v_hash then raise exception 'IDEMPOTENCY_CONFLICT'; end if;
    if idem.state='COMPLETED' and idem.response_ref is not null then return idem.response_ref::uuid; end if;
    raise exception 'IDEMPOTENCY_IN_PROGRESS';
  end if;
  insert into events.idempotency_keys(scope,idempotency_key,request_hash,state,actor_user_id,request_id)
  values('billing:verify_payment:'||p.business_unit_id::text,p_idempotency_key,v_hash,'IN_PROGRESS',v_actor,iam.current_request_id());

  if p.status<>'RECEIVED' then raise exception 'BILLING_PAYMENT_INVALID_STATE'; end if;
  select coalesce(sum(amount),0) into v_tender_sum from billing.payment_tenders where payment_id=p.id;
  if v_tender_sum<>p.amount then raise exception 'PAYMENT_TENDER_TOTAL_MISMATCH'; end if;
  if exists(select 1 from billing.payment_tenders where payment_id=p.id and status<>'RECEIVED') then raise exception 'BILLING_PAYMENT_INVALID_STATE'; end if;

  update billing.payments set status='VERIFIED',verified_at=now(),verified_by=v_actor,version_no=version_no+1 where id=p.id;
  update billing.payment_tenders set status='VERIFIED' where payment_id=p.id;

  for x in select value from jsonb_array_elements(p_applications) loop
    v_invoice_id:=nullif(x->>'invoice_id','')::uuid; v_amount:=(x->>'amount')::numeric;
    if v_invoice_id is null or v_amount is null or v_amount<=0 then raise exception 'VALIDATION_ERROR: application'; end if;
    select * into i from billing.invoices where id=v_invoice_id for update;
    if i.id is null or i.status<>'ISSUED' or i.legal_entity_id<>p.legal_entity_id or i.business_unit_id<>p.business_unit_id or i.party_id<>p.party_id or i.currency_code<>p.currency_code then raise exception 'PAYMENT_APPLICATION_EXCEEDS_BALANCE'; end if;
    select coalesce(sum(a.amount_applied),0) into v_invoice_applied from billing.payment_applications a
      where a.invoice_id=i.id and a.status='APPLIED' and not exists(select 1 from billing.payment_applications r where r.status='REVERSED' and r.reversed_by_application_id=a.id);
    if v_invoice_applied+v_amount>i.total then raise exception 'PAYMENT_APPLICATION_EXCEEDS_BALANCE'; end if;
    v_payment_applied:=v_payment_applied+v_amount;
    if v_payment_applied>p.amount then raise exception 'PAYMENT_APPLICATION_EXCEEDS_BALANCE'; end if;
    v_app_id:=gen_random_uuid();
    insert into billing.payment_applications(id,payment_id,invoice_id,amount_applied,applied_at,applied_by,status,idempotency_key)
    values(v_app_id,p.id,i.id,v_amount,now(),v_actor,'APPLIED','verify:'||p_idempotency_key||':'||v_invoice_id::text);
    perform billing.emit_event('billing.payment.applied.v1','PAYMENT',p.id,p.business_unit_id,p_idempotency_key,jsonb_build_object('payment_id',p.id,'application_id',v_app_id,'invoice_id',i.id,'amount_applied',v_amount));
  end loop;

  perform audit.write_event('VERIFY_BILLING_PAYMENT','BILLING','PAYMENT',p.id,null,jsonb_build_object('amount',p.amount,'applications_total',v_payment_applied),null,'INFO');
  perform billing.emit_event('billing.payment.verified.v1','PAYMENT',p.id,p.business_unit_id,p_idempotency_key,jsonb_build_object('payment_id',p.id,'party_id',p.party_id,'currency_code',p.currency_code,'amount',p.amount,'applications_total',v_payment_applied));
  update events.idempotency_keys set state='COMPLETED',response_status=200,response_ref=p.id::text,response_body=jsonb_build_object('payment_id',p.id),completed_at=now()
   where scope='billing:verify_payment:'||p.business_unit_id::text and idempotency_key=p_idempotency_key;
  return p.id;
end $$;

create or replace function billing.reject_payment(p_payment_id uuid,p_reason text,p_idempotency_key text)
returns uuid language plpgsql security definer set search_path=''
as $$
declare v_actor uuid:=iam.current_actor_user_id(); p billing.payments%rowtype; idem events.idempotency_keys%rowtype; v_hash text; begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_reason is null or btrim(p_reason)='' or p_idempotency_key is null or btrim(p_idempotency_key)='' then raise exception 'VALIDATION_ERROR'; end if;
  select * into p from billing.payments where id=p_payment_id for update;
  if p.id is null then raise exception 'NOT_FOUND'; end if;
  if not iam.has_permission('BILLING.PAYMENTS.REJECT',p.legal_entity_id,p.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  v_hash:=encode(extensions.digest(convert_to(jsonb_build_object('payment_id',p_payment_id,'reason',p_reason)::text,'UTF8'),'sha256'),'hex');
  select * into idem from events.idempotency_keys where scope='billing:reject_payment:'||p.business_unit_id::text and idempotency_key=p_idempotency_key for update;
  if idem.id is not null then if btrim(idem.request_hash)<>v_hash then raise exception 'IDEMPOTENCY_CONFLICT'; end if; if idem.state='COMPLETED' then return p.id; end if; raise exception 'IDEMPOTENCY_IN_PROGRESS'; end if;
  insert into events.idempotency_keys(scope,idempotency_key,request_hash,state,actor_user_id,request_id) values('billing:reject_payment:'||p.business_unit_id::text,p_idempotency_key,v_hash,'IN_PROGRESS',v_actor,iam.current_request_id());
  if p.status<>'RECEIVED' then raise exception 'BILLING_PAYMENT_INVALID_STATE'; end if;
  update billing.payments set status='REJECTED',rejected_at=now(),rejected_by=v_actor,version_no=version_no+1 where id=p.id;
  update billing.payment_tenders set status='REJECTED' where payment_id=p.id;
  perform audit.write_event('REJECT_BILLING_PAYMENT','BILLING','PAYMENT',p.id,null,jsonb_build_object('reason',p_reason),null,'WARN');
  perform billing.emit_event('billing.payment.rejected.v1','PAYMENT',p.id,p.business_unit_id,p_idempotency_key,jsonb_build_object('payment_id',p.id,'reason',p_reason));
  update events.idempotency_keys set state='COMPLETED',response_status=200,response_ref=p.id::text,response_body=jsonb_build_object('payment_id',p.id),completed_at=now() where scope='billing:reject_payment:'||p.business_unit_id::text and idempotency_key=p_idempotency_key;
  return p.id;
end $$;

create or replace function billing.reverse_payment(p_payment_id uuid,p_reason text,p_idempotency_key text)
returns uuid language plpgsql security definer set search_path=''
as $$
declare v_actor uuid:=iam.current_actor_user_id(); p billing.payments%rowtype; idem events.idempotency_keys%rowtype; v_hash text; v_rev uuid:=gen_random_uuid(); a record; begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_reason is null or btrim(p_reason)='' or p_idempotency_key is null or btrim(p_idempotency_key)='' then raise exception 'VALIDATION_ERROR'; end if;
  select * into p from billing.payments where id=p_payment_id for update;
  if p.id is null then raise exception 'NOT_FOUND'; end if;
  if not iam.has_permission('BILLING.PAYMENTS.REVERSE',p.legal_entity_id,p.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  v_hash:=encode(extensions.digest(convert_to(jsonb_build_object('payment_id',p_payment_id,'reason',p_reason)::text,'UTF8'),'sha256'),'hex');
  select * into idem from events.idempotency_keys where scope='billing:reverse_payment:'||p.business_unit_id::text and idempotency_key=p_idempotency_key for update;
  if idem.id is not null then if btrim(idem.request_hash)<>v_hash then raise exception 'IDEMPOTENCY_CONFLICT'; end if; if idem.state='COMPLETED' and idem.response_ref is not null then return idem.response_ref::uuid; end if; raise exception 'IDEMPOTENCY_IN_PROGRESS'; end if;
  insert into events.idempotency_keys(scope,idempotency_key,request_hash,state,actor_user_id,request_id) values('billing:reverse_payment:'||p.business_unit_id::text,p_idempotency_key,v_hash,'IN_PROGRESS',v_actor,iam.current_request_id());
  if p.status='REVERSED' then raise exception 'PAYMENT_ALREADY_REVERSED'; end if;
  if p.status<>'VERIFIED' then raise exception 'PAYMENT_NOT_VERIFIED'; end if;
  insert into billing.payment_reversals(id,payment_id,reason,requested_by,approved_by,reversed_at) values(v_rev,p.id,btrim(p_reason),v_actor,v_actor,now());
  for a in select pa.* from billing.payment_applications pa where pa.payment_id=p.id and pa.status='APPLIED' and not exists(select 1 from billing.payment_applications r where r.status='REVERSED' and r.reversed_by_application_id=pa.id) loop
    insert into billing.payment_applications(payment_id,invoice_id,amount_applied,applied_at,applied_by,reversed_by_application_id,status,idempotency_key)
    values(p.id,a.invoice_id,a.amount_applied,now(),v_actor,a.id,'REVERSED','reverse:'||p_idempotency_key||':'||a.id::text);
  end loop;
  update billing.payments set status='REVERSED',version_no=version_no+1 where id=p.id;
  update billing.payment_tenders set status='REVERSED' where payment_id=p.id;
  perform audit.write_event('REVERSE_BILLING_PAYMENT','BILLING','PAYMENT',p.id,null,jsonb_build_object('reversal_id',v_rev,'reason',p_reason),null,'WARN');
  perform billing.emit_event('billing.payment.reversed.v1','PAYMENT',p.id,p.business_unit_id,p_idempotency_key,jsonb_build_object('payment_id',p.id,'reversal_id',v_rev,'reason',p_reason));
  update events.idempotency_keys set state='COMPLETED',response_status=200,response_ref=v_rev::text,response_body=jsonb_build_object('payment_id',p.id,'reversal_id',v_rev),completed_at=now() where scope='billing:reverse_payment:'||p.business_unit_id::text and idempotency_key=p_idempotency_key;
  return v_rev;
end $$;
