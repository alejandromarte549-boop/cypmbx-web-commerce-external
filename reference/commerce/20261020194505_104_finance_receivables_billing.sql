-- CYPMBX FASE 6 / ST-6-14 — Receivables + Billing integration
-- Canonical sources: FASE 2E + 11A + 11B.
-- Billing remains owner of invoices/payment applications. Finance owns AR financial view,
-- Treasury/GL effects and compensating reversals. No productive fiscal/accounting policy is seeded.

create table finance.receivables (
  id uuid primary key default gen_random_uuid(),
  legal_entity_id uuid not null references platform.legal_entities(id) on delete restrict,
  receivable_number text not null,
  party_id uuid not null references customer.parties(id) on delete restrict,
  source_domain text not null,
  source_entity_type text not null,
  source_entity_id text not null,
  currency_code char(3) not null references platform.currencies(code) on delete restrict,
  original_amount numeric(20,4) not null,
  due_date date,
  status text not null,
  recognized_at timestamptz not null default now(),
  journal_entry_id uuid references finance.journal_entries(id) on delete restrict,
  idempotency_key text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint finance_receivables_number_nonblank check (btrim(receivable_number)<>''),
  constraint finance_receivables_source_domain_nonblank check (btrim(source_domain)<>''),
  constraint finance_receivables_source_type_nonblank check (btrim(source_entity_type)<>''),
  constraint finance_receivables_source_id_nonblank check (btrim(source_entity_id)<>''),
  constraint finance_receivables_amount_positive check (original_amount>0),
  constraint finance_receivables_status check (status in ('OPEN','PARTIALLY_SETTLED','SETTLED','WRITTEN_OFF')),
  unique(legal_entity_id,receivable_number),
  unique(legal_entity_id,idempotency_key),
  unique(source_domain,source_entity_type,source_entity_id)
);

create index finance_receivables_scope_status_due_idx on finance.receivables(legal_entity_id,status,due_date);
create index finance_receivables_party_idx on finance.receivables(party_id);
create index finance_receivables_journal_idx on finance.receivables(journal_entry_id) where journal_entry_id is not null;

create table finance.receivable_settlements (
  id uuid primary key default gen_random_uuid(),
  receivable_id uuid not null references finance.receivables(id) on delete restrict,
  treasury_transaction_id uuid references finance.treasury_transactions(id) on delete restrict,
  billing_payment_id uuid references billing.payments(id) on delete restrict,
  amount numeric(20,4) not null,
  status text not null,
  reversal_of_settlement_id uuid references finance.receivable_settlements(id) on delete restrict,
  settled_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  constraint finance_receivable_settlements_amount_positive check (amount>0),
  constraint finance_receivable_settlements_status check (status in ('POSTED','REVERSED')),
  constraint finance_receivable_settlements_not_self_reversal check (reversal_of_settlement_id is null or reversal_of_settlement_id<>id)
);

create unique index finance_receivable_settlements_one_reversal_idx
  on finance.receivable_settlements(reversal_of_settlement_id)
  where reversal_of_settlement_id is not null;
create unique index finance_receivable_settlements_billing_payment_uq
  on finance.receivable_settlements(receivable_id,billing_payment_id)
  where billing_payment_id is not null and reversal_of_settlement_id is null;
create index finance_receivable_settlements_receivable_idx on finance.receivable_settlements(receivable_id,settled_at);
create index finance_receivable_settlements_treasury_idx on finance.receivable_settlements(treasury_transaction_id) where treasury_transaction_id is not null;
create index finance_receivable_settlements_billing_idx on finance.receivable_settlements(billing_payment_id) where billing_payment_id is not null;
create index finance_receivable_settlements_status_idx on finance.receivable_settlements(status);

create or replace function finance.receivable_open_balance(p_receivable_id uuid)
returns numeric
language sql
stable
set search_path=''
as $$
  select greatest(0,r.original_amount-coalesce(sum(
    case when s.reversal_of_settlement_id is null and s.status='POSTED' then s.amount else 0 end
  ),0))::numeric
  from finance.receivables r
  left join finance.receivable_settlements s on s.receivable_id=r.id
  where r.id=p_receivable_id
  group by r.original_amount
$$;

create or replace function finance.guard_receivable_scope()
returns trigger
language plpgsql
set search_path=''
as $$
declare v_entity uuid;
begin
  if not exists(select 1 from customer.parties p where p.id=new.party_id) then
    raise exception 'FINANCE_SCOPE_DENIED';
  end if;
  if new.source_domain<>'BILLING' then
    raise exception 'FINANCE_SCOPE_DENIED';
  end if;
  if new.journal_entry_id is not null then
    select legal_entity_id into v_entity from finance.journal_entries where id=new.journal_entry_id;
    if v_entity is null or v_entity<>new.legal_entity_id then
      raise exception 'FINANCE_LEGAL_ENTITY_MISMATCH';
    end if;
  end if;
  return new;
end $$;

create trigger finance_receivables_scope_trg
before insert or update of legal_entity_id,party_id,source_domain,journal_entry_id
on finance.receivables
for each row execute function finance.guard_receivable_scope();

create or replace function finance.guard_receivable_mutation()
returns trigger
language plpgsql
set search_path=''
as $$
begin
  if tg_op='DELETE' then raise exception 'RECEIVABLE_IMMUTABLE'; end if;
  if new.legal_entity_id<>old.legal_entity_id
     or new.receivable_number<>old.receivable_number
     or new.party_id<>old.party_id
     or new.source_domain<>old.source_domain
     or new.source_entity_type<>old.source_entity_type
     or new.source_entity_id<>old.source_entity_id
     or new.currency_code<>old.currency_code
     or new.original_amount<>old.original_amount
     or new.due_date is distinct from old.due_date
     or new.idempotency_key<>old.idempotency_key
     or new.recognized_at<>old.recognized_at
     or new.created_at<>old.created_at then
    raise exception 'RECEIVABLE_IMMUTABLE';
  end if;
  if old.status='WRITTEN_OFF' and new.status<>'WRITTEN_OFF' then raise exception 'RECEIVABLE_IMMUTABLE'; end if;
  if old.journal_entry_id is not null and new.journal_entry_id is distinct from old.journal_entry_id then raise exception 'RECEIVABLE_IMMUTABLE'; end if;
  return new;
end $$;

create trigger finance_receivables_mutation_guard_trg
before update or delete on finance.receivables
for each row execute function finance.guard_receivable_mutation();

create or replace function finance.guard_receivable_settlement_scope()
returns trigger
language plpgsql
set search_path=''
as $$
declare
  v_r finance.receivables%rowtype;
  v_tx finance.treasury_transactions%rowtype;
  v_pay billing.payments%rowtype;
  v_original finance.receivable_settlements%rowtype;
begin
  select * into v_r from finance.receivables where id=new.receivable_id;
  if v_r.id is null then raise exception 'FINANCE_SCOPE_DENIED'; end if;

  if new.treasury_transaction_id is not null then
    select * into v_tx from finance.treasury_transactions where id=new.treasury_transaction_id;
    if v_tx.id is null or v_tx.legal_entity_id<>v_r.legal_entity_id or v_tx.currency_code<>v_r.currency_code then
      raise exception 'FINANCE_LEGAL_ENTITY_MISMATCH';
    end if;
  end if;

  if new.billing_payment_id is not null then
    select * into v_pay from billing.payments where id=new.billing_payment_id;
    if v_pay.id is null or v_pay.legal_entity_id<>v_r.legal_entity_id or v_pay.party_id<>v_r.party_id or v_pay.currency_code<>v_r.currency_code then
      raise exception 'FINANCE_LEGAL_ENTITY_MISMATCH';
    end if;
  end if;

  if new.reversal_of_settlement_id is not null then
    select * into v_original from finance.receivable_settlements where id=new.reversal_of_settlement_id;
    if v_original.id is null or v_original.receivable_id<>new.receivable_id or v_original.amount<>new.amount
       or v_original.billing_payment_id is distinct from new.billing_payment_id then
      raise exception 'FINANCE_SCOPE_DENIED';
    end if;
  end if;
  return new;
end $$;

create trigger finance_receivable_settlements_scope_trg
before insert or update of receivable_id,treasury_transaction_id,billing_payment_id,amount,reversal_of_settlement_id
on finance.receivable_settlements
for each row execute function finance.guard_receivable_settlement_scope();

create or replace function finance.guard_receivable_settlement_mutation()
returns trigger
language plpgsql
set search_path=''
as $$
begin
  if tg_op='DELETE' then raise exception 'RECEIVABLE_SETTLEMENT_IMMUTABLE'; end if;
  if old.status='REVERSED' then raise exception 'RECEIVABLE_SETTLEMENT_IMMUTABLE'; end if;
  if old.status='POSTED' then
    if new.status='REVERSED'
       and new.receivable_id=old.receivable_id
       and new.treasury_transaction_id is not distinct from old.treasury_transaction_id
       and new.billing_payment_id is not distinct from old.billing_payment_id
       and new.amount=old.amount
       and new.reversal_of_settlement_id is not distinct from old.reversal_of_settlement_id
       and new.settled_at=old.settled_at
       and new.created_at=old.created_at then
      return new;
    end if;
    if new.status='POSTED' and new is not distinct from old then return new; end if;
    raise exception 'RECEIVABLE_SETTLEMENT_IMMUTABLE';
  end if;
  return new;
end $$;

create trigger finance_receivable_settlements_mutation_guard_trg
before update or delete on finance.receivable_settlements
for each row execute function finance.guard_receivable_settlement_mutation();

create or replace function finance.recalculate_receivable_status_internal(p_receivable_id uuid)
returns text
language plpgsql
security definer
set search_path=''
as $$
declare v_r finance.receivables%rowtype; v_open numeric; v_status text;
begin
  select * into v_r from finance.receivables where id=p_receivable_id for update;
  if v_r.id is null then raise exception 'FINANCE_SCOPE_DENIED'; end if;
  if v_r.status='WRITTEN_OFF' then return v_r.status; end if;
  v_open:=finance.receivable_open_balance(v_r.id);
  v_status:=case when v_open<=0 then 'SETTLED' when v_open<v_r.original_amount then 'PARTIALLY_SETTLED' else 'OPEN' end;
  update finance.receivables set status=v_status,updated_at=now() where id=v_r.id;
  return v_status;
end $$;

create or replace function finance.recognize_billing_receivable(
  p_invoice_id uuid,
  p_source_event_id uuid,
  p_idempotency_key text,
  p_actor_user_id uuid,
  p_request_id uuid default null,
  p_correlation_id uuid default null
)
returns uuid
language plpgsql
security definer
set search_path=''
as $$
declare
  v_invoice billing.invoices%rowtype;
  v_id uuid:=gen_random_uuid();
  v_number text;
  v_idem events.idempotency_keys%rowtype;
  v_key text;
  v_hash char(64);
  v_corr uuid:=coalesce(p_correlation_id,gen_random_uuid());
  v_existing uuid;
begin
  if p_invoice_id is null or p_source_event_id is null or p_actor_user_id is null
     or p_idempotency_key is null or btrim(p_idempotency_key)='' then
    raise exception 'FINANCE_SCOPE_DENIED';
  end if;

  select r.id into v_existing
  from finance.receivables r
  where r.source_domain='BILLING' and r.source_entity_type='INVOICE' and r.source_entity_id=p_invoice_id::text;
  if v_existing is not null then return v_existing; end if;

  select * into v_invoice from billing.invoices where id=p_invoice_id for share;
  if v_invoice.id is null or v_invoice.status<>'ISSUED' or v_invoice.total<=0 then raise exception 'FINANCE_SCOPE_DENIED'; end if;

  v_key:=v_invoice.legal_entity_id::text||':'||p_idempotency_key;
  v_hash:=encode(extensions.digest(convert_to(jsonb_build_object(
    'invoice_id',p_invoice_id,'source_event_id',p_source_event_id,'invoice_number',v_invoice.invoice_number,
    'party_id',v_invoice.party_id,'currency_code',v_invoice.currency_code,'amount',v_invoice.total
  )::text,'UTF8'),'sha256'),'hex');

  insert into events.idempotency_keys(scope,idempotency_key,request_hash,state,actor_user_id,request_id)
  values('finance.RecognizeBillingReceivable',v_key,v_hash,'IN_PROGRESS',p_actor_user_id,p_request_id)
  on conflict(scope,idempotency_key) do nothing;
  select * into v_idem from events.idempotency_keys
   where scope='finance.RecognizeBillingReceivable' and idempotency_key=v_key for update;
  if v_idem.request_hash<>v_hash then raise exception 'IDEMPOTENCY_CONFLICT'; end if;
  if v_idem.state='COMPLETED' then return (v_idem.response_body->>'receivable_id')::uuid; end if;

  v_number:='REC-'||upper(replace(v_id::text,'-',''));
  insert into finance.receivables(
    id,legal_entity_id,receivable_number,party_id,source_domain,source_entity_type,source_entity_id,
    currency_code,original_amount,due_date,status,journal_entry_id,idempotency_key
  ) values (
    v_id,v_invoice.legal_entity_id,v_number,v_invoice.party_id,'BILLING','INVOICE',v_invoice.id::text,
    v_invoice.currency_code::char(3),v_invoice.total,null,'OPEN',null,p_idempotency_key
  );

  insert into audit.events(
    actor_user_id,legal_entity_id,request_id,correlation_id,source_component,action,
    entity_domain,entity_type,entity_id,before_data,after_data,severity,metadata
  ) values (
    p_actor_user_id,v_invoice.legal_entity_id,p_request_id,v_corr,'finance.recognize_billing_receivable','RECOGNIZE',
    'FINANCE','RECEIVABLE',v_id,null,
    jsonb_build_object('status','OPEN','amount',v_invoice.total,'currency_code',v_invoice.currency_code),
    'INFO',jsonb_build_object('invoice_id',v_invoice.id,'source_event_id',p_source_event_id)
  );

  insert into events.outbox(
    event_type,schema_version,aggregate_domain,aggregate_type,aggregate_id,legal_entity_id,
    actor_user_id,request_id,correlation_id,idempotency_key,payload
  ) values (
    'finance.receivable.recognized.v1',1,'FINANCE','RECEIVABLE',v_id,v_invoice.legal_entity_id,
    p_actor_user_id,p_request_id,v_corr,'finance:receivable:recognized:'||v_id::text,
    jsonb_build_object('receivable_id',v_id,'invoice_id',v_invoice.id,'party_id',v_invoice.party_id,
      'amount',v_invoice.total,'currency_code',v_invoice.currency_code)
  );

  update events.idempotency_keys
     set state='COMPLETED',response_status=200,response_ref='finance.receivables:'||v_id::text,
         response_body=jsonb_build_object('receivable_id',v_id),completed_at=now()
   where id=v_idem.id;
  return v_id;
end $$;

create or replace function finance.record_verified_billing_payment(
  p_billing_payment_id uuid,
  p_source_event_id uuid,
  p_financial_account_id uuid,
  p_posting_rule_version_id uuid,
  p_actor_user_id uuid,
  p_request_id uuid default null,
  p_correlation_id uuid default null
)
returns uuid
language plpgsql
security definer
set search_path=''
as $$
declare
  v_pay billing.payments%rowtype;
  v_fa finance.financial_accounts%rowtype;
  v_existing_tx uuid;
  v_tx_id uuid;
  v_idem events.idempotency_keys%rowtype;
  v_key text;
  v_hash char(64);
  v_corr uuid:=coalesce(p_correlation_id,gen_random_uuid());
  v_app record;
  v_r finance.receivables%rowtype;
  v_open numeric;
  v_settlement_id uuid;
  v_status text;
begin
  if p_billing_payment_id is null or p_source_event_id is null or p_financial_account_id is null
     or p_posting_rule_version_id is null or p_actor_user_id is null then
    raise exception 'FINANCE_SCOPE_DENIED';
  end if;

  select t.id into v_existing_tx
  from finance.treasury_transactions t
  where t.source_domain='BILLING' and t.source_entity_type='PAYMENT'
    and t.source_entity_id=p_billing_payment_id::text and t.source_event_id=p_source_event_id
  order by t.created_at limit 1;
  if v_existing_tx is not null then return v_existing_tx; end if;

  select * into v_pay from billing.payments where id=p_billing_payment_id for share;
  if v_pay.id is null or v_pay.status<>'VERIFIED' then raise exception 'FINANCE_SCOPE_DENIED'; end if;

  select * into v_fa from finance.financial_accounts where id=p_financial_account_id for share;
  if v_fa.id is null or v_fa.status<>'ACTIVE' or v_fa.legal_entity_id<>v_pay.legal_entity_id
     or v_fa.currency_code<>v_pay.currency_code then
    raise exception 'FINANCE_LEGAL_ENTITY_MISMATCH';
  end if;

  v_key:='billing-payment:'||v_pay.id::text||':event:'||p_source_event_id::text;
  v_hash:=encode(extensions.digest(convert_to(jsonb_build_object(
    'billing_payment_id',v_pay.id,'source_event_id',p_source_event_id,
    'financial_account_id',p_financial_account_id,'posting_rule_version_id',p_posting_rule_version_id,
    'payment_version',v_pay.version_no,'amount',v_pay.amount,'currency_code',v_pay.currency_code
  )::text,'UTF8'),'sha256'),'hex');

  insert into events.idempotency_keys(scope,idempotency_key,request_hash,state,actor_user_id,request_id)
  values('finance.RecordVerifiedBillingPayment',v_key,v_hash,'IN_PROGRESS',p_actor_user_id,p_request_id)
  on conflict(scope,idempotency_key) do nothing;
  select * into v_idem from events.idempotency_keys
   where scope='finance.RecordVerifiedBillingPayment' and idempotency_key=v_key for update;
  if v_idem.request_hash<>v_hash then raise exception 'IDEMPOTENCY_CONFLICT'; end if;
  if v_idem.state='COMPLETED' then return (v_idem.response_body->>'treasury_transaction_id')::uuid; end if;

  v_tx_id:=finance.create_treasury_transaction(
    v_pay.legal_entity_id,'BILLING_PAYMENT_RECEIPT',coalesce(v_pay.verified_at,v_pay.received_at)::date,
    v_pay.currency_code::char(3),v_pay.amount,null,p_financial_account_id,
    'BILLING','PAYMENT',v_pay.id::text,'billing-payment:'||v_pay.id::text||':'||p_source_event_id::text,
    p_actor_user_id,v_pay.party_id,p_source_event_id,'Verified Billing payment '||v_pay.payment_number,
    false,false,p_request_id,v_corr
  );
  perform finance.execute_treasury_transaction(v_tx_id,p_posting_rule_version_id,p_actor_user_id,p_request_id,v_corr);

  for v_app in
    select a.invoice_id,sum(a.amount_applied)::numeric(20,4) as amount_applied
    from billing.payment_applications a
    where a.payment_id=v_pay.id and a.status='APPLIED'
      and not exists(
        select 1 from billing.payment_applications x
        where x.status='REVERSED' and x.reversed_by_application_id=a.id
      )
    group by a.invoice_id
    order by a.invoice_id
  loop
    select * into v_r from finance.receivables r
    where r.source_domain='BILLING' and r.source_entity_type='INVOICE' and r.source_entity_id=v_app.invoice_id::text
    for update;
    if v_r.id is null or v_r.legal_entity_id<>v_pay.legal_entity_id or v_r.party_id<>v_pay.party_id
       or v_r.currency_code<>v_pay.currency_code or v_r.status='WRITTEN_OFF' then
      raise exception 'FINANCE_SCOPE_DENIED';
    end if;
    v_open:=finance.receivable_open_balance(v_r.id);
    if v_app.amount_applied>v_open then raise exception 'RECEIVABLE_SETTLEMENT_EXCEEDS_BALANCE'; end if;

    v_settlement_id:=gen_random_uuid();
    insert into finance.receivable_settlements(
      id,receivable_id,treasury_transaction_id,billing_payment_id,amount,status
    ) values (
      v_settlement_id,v_r.id,v_tx_id,v_pay.id,v_app.amount_applied,'POSTED'
    );
    v_status:=finance.recalculate_receivable_status_internal(v_r.id);
  end loop;

  insert into audit.events(
    actor_user_id,legal_entity_id,request_id,correlation_id,source_component,action,
    entity_domain,entity_type,entity_id,before_data,after_data,severity,metadata
  ) values (
    p_actor_user_id,v_pay.legal_entity_id,p_request_id,v_corr,'finance.record_verified_billing_payment','RECORD',
    'FINANCE','BILLING_PAYMENT',v_pay.id,null,
    jsonb_build_object('treasury_transaction_id',v_tx_id,'amount',v_pay.amount,'currency_code',v_pay.currency_code),
    'INFO',jsonb_build_object('source_event_id',p_source_event_id)
  );

  insert into events.outbox(
    event_type,schema_version,aggregate_domain,aggregate_type,aggregate_id,legal_entity_id,
    actor_user_id,request_id,correlation_id,idempotency_key,payload
  ) values (
    'finance.billing_payment.recorded.v1',1,'FINANCE','BILLING_PAYMENT',v_pay.id,v_pay.legal_entity_id,
    p_actor_user_id,p_request_id,v_corr,'finance:billing_payment:recorded:'||p_source_event_id::text,
    jsonb_build_object('billing_payment_id',v_pay.id,'source_event_id',p_source_event_id,
      'treasury_transaction_id',v_tx_id,'amount',v_pay.amount,'currency_code',v_pay.currency_code)
  );

  update events.idempotency_keys
     set state='COMPLETED',response_status=200,response_ref='finance.treasury_transactions:'||v_tx_id::text,
         response_body=jsonb_build_object('treasury_transaction_id',v_tx_id),completed_at=now()
   where id=v_idem.id;
  return v_tx_id;
end $$;

create or replace function finance.reverse_billing_payment_effect(
  p_billing_payment_id uuid,
  p_source_event_id uuid,
  p_actor_user_id uuid,
  p_request_id uuid default null,
  p_correlation_id uuid default null
)
returns uuid
language plpgsql
security definer
set search_path=''
as $$
declare
  v_pay billing.payments%rowtype;
  v_billing_reversal billing.payment_reversals%rowtype;
  v_original_tx finance.treasury_transactions%rowtype;
  v_reversal_tx uuid;
  v_idem events.idempotency_keys%rowtype;
  v_key text;
  v_hash char(64);
  v_corr uuid:=coalesce(p_correlation_id,gen_random_uuid());
  v_s finance.receivable_settlements%rowtype;
  v_new_id uuid;
begin
  if p_billing_payment_id is null or p_source_event_id is null or p_actor_user_id is null then
    raise exception 'FINANCE_SCOPE_DENIED';
  end if;

  v_key:='billing-payment:'||p_billing_payment_id::text||':reversal-event:'||p_source_event_id::text;
  select * into v_idem from events.idempotency_keys
   where scope='finance.ReverseBillingPaymentEffect' and idempotency_key=v_key for update;
  if v_idem.id is not null and v_idem.state='COMPLETED' then
    return (v_idem.response_body->>'treasury_transaction_id')::uuid;
  end if;

  select * into v_pay from billing.payments where id=p_billing_payment_id for share;
  if v_pay.id is null or v_pay.status<>'REVERSED' then raise exception 'FINANCE_SCOPE_DENIED'; end if;
  select * into v_billing_reversal from billing.payment_reversals where payment_id=v_pay.id for share;
  if v_billing_reversal.id is null then raise exception 'FINANCE_SCOPE_DENIED'; end if;
  select * into v_original_tx from finance.treasury_transactions t
   where t.source_domain='BILLING' and t.source_entity_type='PAYMENT' and t.source_entity_id=v_pay.id::text
     and t.reversal_of_transaction_id is null
   order by t.created_at limit 1 for update;
  if v_original_tx.id is null or v_original_tx.status not in ('COMPLETED','REVERSED') then raise exception 'FINANCE_SCOPE_DENIED'; end if;

  v_hash:=encode(extensions.digest(convert_to(jsonb_build_object(
    'billing_payment_id',v_pay.id,'source_event_id',p_source_event_id,'billing_reversal_id',v_billing_reversal.id,
    'payment_version',v_pay.version_no,'original_treasury_transaction_id',v_original_tx.id
  )::text,'UTF8'),'sha256'),'hex');

  if v_idem.id is null then
    insert into events.idempotency_keys(scope,idempotency_key,request_hash,state,actor_user_id,request_id)
    values('finance.ReverseBillingPaymentEffect',v_key,v_hash,'IN_PROGRESS',p_actor_user_id,p_request_id)
    on conflict(scope,idempotency_key) do nothing;
    select * into v_idem from events.idempotency_keys
     where scope='finance.ReverseBillingPaymentEffect' and idempotency_key=v_key for update;
  end if;
  if v_idem.request_hash<>v_hash then raise exception 'IDEMPOTENCY_CONFLICT'; end if;
  if v_idem.state='COMPLETED' then return (v_idem.response_body->>'treasury_transaction_id')::uuid; end if;

  v_reversal_tx:=finance.reverse_treasury_transaction(
    v_original_tx.id,v_billing_reversal.reversed_at::date,v_billing_reversal.reason,
    p_actor_user_id,p_request_id,v_corr
  );

  for v_s in
    select * from finance.receivable_settlements s
    where s.billing_payment_id=v_pay.id and s.reversal_of_settlement_id is null and s.status='POSTED'
    order by s.id for update
  loop
    update finance.receivable_settlements set status='REVERSED' where id=v_s.id;
    v_new_id:=gen_random_uuid();
    insert into finance.receivable_settlements(
      id,receivable_id,treasury_transaction_id,billing_payment_id,amount,status,reversal_of_settlement_id
    ) values (
      v_new_id,v_s.receivable_id,v_reversal_tx,v_pay.id,v_s.amount,'POSTED',v_s.id
    );
    perform finance.recalculate_receivable_status_internal(v_s.receivable_id);
  end loop;

  insert into audit.events(
    actor_user_id,legal_entity_id,request_id,correlation_id,source_component,action,
    entity_domain,entity_type,entity_id,before_data,after_data,severity,metadata
  ) values (
    p_actor_user_id,v_pay.legal_entity_id,p_request_id,v_corr,'finance.reverse_billing_payment_effect','REVERSE',
    'FINANCE','BILLING_PAYMENT',v_pay.id,
    jsonb_build_object('treasury_transaction_id',v_original_tx.id),
    jsonb_build_object('treasury_transaction_id',v_reversal_tx,'billing_reversal_id',v_billing_reversal.id),
    'WARN',jsonb_build_object('source_event_id',p_source_event_id,'reason',v_billing_reversal.reason)
  );

  update events.idempotency_keys
     set state='COMPLETED',response_status=200,response_ref='finance.treasury_transactions:'||v_reversal_tx::text,
         response_body=jsonb_build_object('treasury_transaction_id',v_reversal_tx),completed_at=now()
   where id=v_idem.id;
  return v_reversal_tx;
end $$;

alter table finance.receivables enable row level security;
alter table finance.receivable_settlements enable row level security;

revoke all on finance.receivables,finance.receivable_settlements from public,anon,authenticated,app_api,app_worker;
revoke all on function finance.receivable_open_balance(uuid) from public,anon,authenticated;
revoke all on function finance.recalculate_receivable_status_internal(uuid) from public,anon,authenticated,app_api,app_worker;
revoke all on function finance.recognize_billing_receivable(uuid,uuid,text,uuid,uuid,uuid) from public,anon,authenticated,app_api;
revoke all on function finance.record_verified_billing_payment(uuid,uuid,uuid,uuid,uuid,uuid,uuid) from public,anon,authenticated,app_api;
revoke all on function finance.reverse_billing_payment_effect(uuid,uuid,uuid,uuid,uuid) from public,anon,authenticated,app_api;

grant execute on function finance.receivable_open_balance(uuid) to app_api,app_worker;
grant execute on function finance.recognize_billing_receivable(uuid,uuid,text,uuid,uuid,uuid) to app_worker;
grant execute on function finance.record_verified_billing_payment(uuid,uuid,uuid,uuid,uuid,uuid,uuid) to app_worker;
grant execute on function finance.reverse_billing_payment_effect(uuid,uuid,uuid,uuid,uuid) to app_worker;

alter default privileges in schema finance revoke all on tables from public,anon,authenticated;
alter default privileges in schema finance revoke all on functions from public,anon,authenticated;
