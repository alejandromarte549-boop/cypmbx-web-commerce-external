-- CYPMBX FASE 4 — Billing invoice/adjustment foundation

create table billing.invoices (
  id uuid primary key default gen_random_uuid(),
  legal_entity_id uuid not null references platform.legal_entities(id),
  business_unit_id uuid not null references platform.business_units(id),
  sales_order_id uuid not null references sales.sales_orders(id),
  party_id uuid not null references customer.parties(id),
  seller_profile_id uuid not null references commercial.seller_profiles(id),
  invoice_number text not null,
  fiscal_document_type_id uuid references billing.fiscal_document_types(id),
  fiscal_sequence_id uuid references billing.fiscal_sequences(id),
  fiscal_authorization_id uuid references billing.fiscal_authorizations(id),
  fiscal_external_ref text,
  status text not null default 'ISSUED' check (status in ('ISSUED','VOIDED')),
  currency_code text not null references platform.currencies(code),
  subtotal numeric(20,4) not null check (subtotal>=0),
  discount_amount numeric(20,4) not null check (discount_amount>=0),
  tax_amount numeric(20,4) not null check (tax_amount>=0),
  total numeric(20,4) not null check (total>=0),
  issued_at timestamptz not null default now(),
  issued_by uuid not null references iam.users(id),
  voided_at timestamptz,
  voided_by uuid references iam.users(id),
  void_reason text,
  idempotency_key text not null,
  created_at timestamptz not null default now(),
  version_no integer not null default 1 check (version_no>0),
  constraint billing_invoice_number_uq unique(legal_entity_id,invoice_number),
  constraint billing_invoice_idempotency_uq unique(business_unit_id,idempotency_key),
  constraint billing_invoice_void_fields_ck check ((status='ISSUED' and voided_at is null and voided_by is null) or (status='VOIDED' and voided_at is not null and voided_by is not null and void_reason is not null))
);

create unique index billing_invoice_one_active_per_order_idx on billing.invoices(sales_order_id) where status='ISSUED';
create index billing_invoices_party_issued_idx on billing.invoices(party_id,issued_at desc);
create index billing_invoices_status_idx on billing.invoices(status);
create index billing_invoices_fiscal_external_ref_idx on billing.invoices(fiscal_external_ref) where fiscal_external_ref is not null;

create table billing.invoice_lines (
  id uuid primary key default gen_random_uuid(),
  invoice_id uuid not null references billing.invoices(id),
  line_no integer not null check (line_no>0),
  sales_order_line_id uuid not null references sales.sales_order_lines(id),
  line_type text not null check (line_type in ('PRODUCT','SERVICE')),
  product_id uuid references inventory.products(id),
  description_snapshot text not null,
  quantity numeric(20,4) not null check (quantity>0),
  cost_snapshot numeric(20,4),
  bp_assignment_id uuid references bp.product_assignments(id),
  bp_profile_version_id uuid references bp.profile_versions(id),
  price_level_id uuid references bp.price_levels(id),
  bp_authorization_id uuid references bp.price_authorizations(id),
  warehouse_snapshot uuid references inventory.warehouses(id),
  unit_price numeric(20,4) not null check (unit_price>=0),
  discount_amount numeric(20,4) not null default 0 check (discount_amount>=0),
  tax_rate_snapshot numeric(20,4) not null default 0 check (tax_rate_snapshot>=0),
  tax_amount numeric(20,4) not null default 0 check (tax_amount>=0),
  subtotal numeric(20,4) not null check (subtotal>=0),
  total numeric(20,4) not null check (total>=0),
  created_at timestamptz not null default now(),
  created_by uuid references iam.users(id),
  constraint billing_invoice_line_uq unique(invoice_id,line_no),
  constraint billing_invoice_order_line_uq unique(invoice_id,sales_order_line_id)
);

create index billing_invoice_lines_order_line_idx on billing.invoice_lines(sales_order_line_id);
create index billing_invoice_lines_product_idx on billing.invoice_lines(product_id) where product_id is not null;

create table billing.invoice_serial_links (
  id uuid primary key default gen_random_uuid(),
  invoice_line_id uuid not null references billing.invoice_lines(id),
  serial_id uuid not null references inventory.serials(id),
  sales_fulfillment_line_id uuid,
  linked_at timestamptz not null default now(),
  linked_by uuid references iam.users(id),
  constraint billing_invoice_serial_link_uq unique(invoice_line_id,serial_id)
);

create index billing_invoice_serial_links_serial_idx on billing.invoice_serial_links(serial_id);

create table billing.adjustment_documents (
  id uuid primary key default gen_random_uuid(),
  legal_entity_id uuid not null references platform.legal_entities(id),
  original_invoice_id uuid not null references billing.invoices(id),
  adjustment_type text not null check (adjustment_type in ('CREDIT_NOTE','DEBIT_NOTE','VOID_REVERSAL','OTHER_APPROVED')),
  adjustment_number text,
  status text not null default 'REQUESTED' check (status in ('REQUESTED','APPROVED','ISSUED','REJECTED','CANCELLED')),
  reason text not null,
  subtotal_delta numeric(20,4) not null default 0,
  tax_delta numeric(20,4) not null default 0,
  total_delta numeric(20,4) not null default 0,
  fiscal_external_ref text,
  requested_by uuid not null references iam.users(id),
  approved_by uuid references iam.users(id),
  issued_at timestamptz,
  idempotency_key text not null,
  created_at timestamptz not null default now(),
  constraint billing_adjustment_idempotency_uq unique(legal_entity_id,idempotency_key),
  constraint billing_adjustment_approval_ck check (status not in ('APPROVED','ISSUED') or approved_by is not null),
  constraint billing_adjustment_issue_ck check (status<>'ISSUED' or (issued_at is not null and adjustment_number is not null))
);

create index billing_adjustments_invoice_status_idx on billing.adjustment_documents(original_invoice_id,status);
