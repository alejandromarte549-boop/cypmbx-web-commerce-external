-- CYPMBX FASE 4 — Billing Payment application core

create table billing.payments (
  id uuid primary key default gen_random_uuid(),
  legal_entity_id uuid not null references platform.legal_entities(id),
  business_unit_id uuid not null references platform.business_units(id),
  party_id uuid not null references customer.parties(id),
  payment_number text not null,
  currency_code text not null references platform.currencies(code),
  amount numeric(20,4) not null check (amount>0),
  status text not null default 'RECEIVED' check (status in ('RECEIVED','VERIFIED','REJECTED','REVERSED')),
  received_at timestamptz not null default now(),
  received_by uuid not null references iam.users(id),
  verified_at timestamptz,
  verified_by uuid references iam.users(id),
  rejected_at timestamptz,
  rejected_by uuid references iam.users(id),
  evidence_file_id uuid references documents.files(id),
  source_channel text not null,
  idempotency_key text not null,
  created_at timestamptz not null default now(),
  version_no integer not null default 1 check (version_no>0),
  constraint billing_payment_number_uq unique(legal_entity_id,payment_number),
  constraint billing_payment_idempotency_uq unique(business_unit_id,idempotency_key),
  constraint billing_payment_source_channel_ck check (btrim(source_channel)<>''),
  constraint billing_payment_state_fields_ck check (
    (status='RECEIVED' and verified_at is null and verified_by is null and rejected_at is null and rejected_by is null)
    or (status='VERIFIED' and verified_at is not null and verified_by is not null and rejected_at is null and rejected_by is null)
    or (status='REJECTED' and rejected_at is not null and rejected_by is not null and verified_at is null and verified_by is null)
    or (status='REVERSED' and verified_at is not null and verified_by is not null and rejected_at is null and rejected_by is null)
  )
);

create index billing_payments_party_status_received_idx on billing.payments(party_id,status,received_at desc);
create index billing_payments_bu_status_received_idx on billing.payments(business_unit_id,status,received_at desc);

create table billing.payment_tenders (
  id uuid primary key default gen_random_uuid(),
  payment_id uuid not null references billing.payments(id),
  line_no integer not null check (line_no>0),
  method text not null check (method in ('CASH','BANK_TRANSFER','CARD','DEPOSIT','CHECK','COD','EXTERNAL_FINANCING','OTHER_APPROVED')),
  amount numeric(20,4) not null check (amount>0),
  external_reference text,
  financial_account_hint text,
  evidence_file_id uuid references documents.files(id),
  status text not null default 'RECEIVED' check (status in ('RECEIVED','VERIFIED','REJECTED','REVERSED')),
  metadata jsonb not null default '{}'::jsonb,
  constraint billing_payment_tender_line_uq unique(payment_id,line_no)
);

create index billing_payment_tenders_payment_status_idx on billing.payment_tenders(payment_id,status);
create index billing_payment_tenders_external_ref_idx on billing.payment_tenders(external_reference) where external_reference is not null;

create table billing.payment_applications (
  id uuid primary key default gen_random_uuid(),
  payment_id uuid not null references billing.payments(id),
  invoice_id uuid not null references billing.invoices(id),
  amount_applied numeric(20,4) not null check (amount_applied>0),
  applied_at timestamptz not null default now(),
  applied_by uuid not null references iam.users(id),
  reversed_by_application_id uuid references billing.payment_applications(id),
  status text not null default 'APPLIED' check (status in ('APPLIED','REVERSED')),
  idempotency_key text,
  constraint billing_payment_application_reversal_ck check (
    (status='APPLIED' and reversed_by_application_id is null)
    or (status='REVERSED' and reversed_by_application_id is not null)
  )
);

create unique index billing_payment_application_idem_uq on billing.payment_applications(payment_id,idempotency_key) where idempotency_key is not null;
create unique index billing_payment_application_single_reversal_uq on billing.payment_applications(reversed_by_application_id) where reversed_by_application_id is not null;
create index billing_payment_applications_invoice_idx on billing.payment_applications(invoice_id,applied_at);
create index billing_payment_applications_payment_idx on billing.payment_applications(payment_id,applied_at);

create table billing.payment_reversals (
  id uuid primary key default gen_random_uuid(),
  payment_id uuid not null references billing.payments(id),
  reason text not null,
  requested_by uuid not null references iam.users(id),
  approved_by uuid not null references iam.users(id),
  reversed_at timestamptz not null default now(),
  replacement_payment_id uuid references billing.payments(id),
  created_at timestamptz not null default now(),
  constraint billing_payment_reversal_payment_uq unique(payment_id),
  constraint billing_payment_reversal_reason_ck check (btrim(reason)<>'')
);

create index billing_payment_reversals_replacement_idx on billing.payment_reversals(replacement_payment_id) where replacement_payment_id is not null;
