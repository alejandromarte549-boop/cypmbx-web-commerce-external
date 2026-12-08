-- CYPMBX FASE 4 — Billing/Fiscal foundation core

create schema if not exists billing authorization postgres;
revoke all on schema billing from public,anon,authenticated;
grant usage on schema billing to app_api,app_worker;

create table billing.fiscal_document_types (
  id uuid primary key default gen_random_uuid(),
  legal_entity_id uuid not null references platform.legal_entities(id),
  code text not null,
  name text not null,
  tax_rate_default numeric(20,4),
  electronic boolean not null default false,
  status text not null default 'INACTIVE' check (status in ('ACTIVE','INACTIVE','RETIRED')),
  valid_from timestamptz not null default now(),
  valid_to timestamptz,
  configuration jsonb not null default '{}'::jsonb,
  version_no integer not null default 1 check (version_no>0),
  created_at timestamptz not null default now(),
  created_by uuid references iam.users(id),
  updated_at timestamptz not null default now(),
  updated_by uuid references iam.users(id),
  constraint billing_fiscal_doc_type_rate_ck check (tax_rate_default is null or tax_rate_default>=0),
  constraint billing_fiscal_doc_type_dates_ck check (valid_to is null or valid_to>=valid_from),
  constraint billing_fiscal_doc_type_code_uq unique(legal_entity_id,code,version_no)
);

create table billing.fiscal_sequences (
  id uuid primary key default gen_random_uuid(),
  legal_entity_id uuid not null references platform.legal_entities(id),
  fiscal_document_type_id uuid not null references billing.fiscal_document_types(id),
  series text not null default '',
  prefix text not null default '',
  next_number bigint not null check (next_number>0),
  start_number bigint not null check (start_number>0),
  end_number bigint,
  valid_from timestamptz not null default now(),
  valid_to timestamptz,
  status text not null default 'INACTIVE' check (status in ('ACTIVE','INACTIVE','EXHAUSTED','RETIRED')),
  external_authorization_ref text,
  version_no integer not null default 1 check (version_no>0),
  created_at timestamptz not null default now(),
  created_by uuid references iam.users(id),
  updated_at timestamptz not null default now(),
  updated_by uuid references iam.users(id),
  constraint billing_fiscal_sequence_range_ck check (end_number is null or end_number>=start_number),
  constraint billing_fiscal_sequence_next_ck check (next_number>=start_number and (end_number is null or next_number<=end_number+1)),
  constraint billing_fiscal_sequence_dates_ck check (valid_to is null or valid_to>=valid_from),
  constraint billing_fiscal_sequence_uq unique(legal_entity_id,fiscal_document_type_id,series,version_no)
);

create table billing.fiscal_authorizations (
  id uuid primary key default gen_random_uuid(),
  legal_entity_id uuid not null references platform.legal_entities(id),
  fiscal_document_type_id uuid not null references billing.fiscal_document_types(id),
  party_id uuid not null references customer.parties(id),
  sales_order_id uuid references sales.sales_orders(id),
  requested_amount numeric(20,4) not null check (requested_amount>=0),
  tax_rate_snapshot numeric(20,4) not null default 0 check (tax_rate_snapshot>=0),
  status text not null default 'REQUESTED' check (status in ('REQUESTED','AUTHORIZED','REJECTED','EXPIRED','CONSUMED','CANCELLED')),
  token_hash text,
  requested_at timestamptz not null default now(),
  requested_by uuid not null references iam.users(id),
  decided_at timestamptz,
  decided_by uuid references iam.users(id),
  expires_at timestamptz not null,
  consumed_at timestamptz,
  consumed_by uuid references iam.users(id),
  reason text,
  version_no integer not null default 1 check (version_no>0),
  constraint billing_fiscal_authorization_dates_ck check (expires_at>=requested_at)
);

create index billing_fiscal_document_types_entity_status_idx on billing.fiscal_document_types(legal_entity_id,status);
create index billing_fiscal_sequences_lookup_idx on billing.fiscal_sequences(legal_entity_id,fiscal_document_type_id,status,valid_from,valid_to);
create index billing_fiscal_authorizations_order_status_idx on billing.fiscal_authorizations(sales_order_id,status);
create index billing_fiscal_authorizations_party_status_idx on billing.fiscal_authorizations(party_id,status);
