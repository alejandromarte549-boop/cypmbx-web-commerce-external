-- CYPMBX FASE 4 — Sales commercial modes + fulfillment core
-- Additive closure of the remaining FASE 2C Sales physical target.

create table sales.layaway_contracts (
  id uuid primary key default gen_random_uuid(),
  sales_order_id uuid not null references sales.sales_orders(id) on delete restrict,
  party_id uuid not null references customer.parties(id),
  inventory_reservation_id uuid not null references inventory.reservations(id),
  contract_number text not null,
  status text not null default 'DRAFT',
  currency_code text not null references platform.currencies(code),
  price_total numeric(20,4) not null,
  initial_pct numeric(12,8) not null default 0,
  initial_amount numeric(20,4) not null default 0,
  financed_principal numeric(20,4) not null default 0,
  term_months integer not null,
  monthly_interest_pct numeric(12,8) not null default 0,
  monthly_interest_amount numeric(20,4) not null default 0,
  scheduled_interest numeric(20,4) not null default 0,
  scheduled_total numeric(20,4) not null,
  installment_amount numeric(20,4) not null,
  grace_days integer not null default 0,
  legal_review_version text,
  activated_at timestamptz,
  completed_at timestamptz,
  cancelled_at timestamptz,
  version_no integer not null default 1,
  created_at timestamptz not null default now(),
  created_by uuid references iam.users(id),
  constraint layaway_contracts_number_nonempty check (btrim(contract_number)<>''),
  constraint layaway_contracts_status check (status in ('DRAFT','ACTIVE','COMPLETED','CANCELLED','DEFAULTED')),
  constraint layaway_contracts_financials check (
    price_total>=0 and initial_pct>=0 and initial_pct<=1 and initial_amount>=0 and initial_amount<=price_total
    and financed_principal>=0 and monthly_interest_pct>=0 and monthly_interest_amount>=0
    and scheduled_interest>=0 and scheduled_total>=0 and installment_amount>=0 and grace_days>=0
  ),
  constraint layaway_contracts_term_positive check (term_months>0),
  constraint layaway_contracts_version_positive check (version_no>0),
  constraint layaway_contracts_order_uq unique(sales_order_id),
  constraint layaway_contracts_number_uq unique(contract_number)
);

create table sales.layaway_schedule (
  id uuid primary key default gen_random_uuid(),
  layaway_contract_id uuid not null references sales.layaway_contracts(id) on delete restrict,
  installment_no integer not null,
  due_date date not null,
  principal_amount numeric(20,4) not null,
  interest_amount numeric(20,4) not null default 0,
  total_amount numeric(20,4) not null,
  status text not null default 'SCHEDULED',
  paid_amount_projection numeric(20,4) not null default 0,
  billing_invoice_ref text,
  created_at timestamptz not null default now(),
  created_by uuid references iam.users(id),
  constraint layaway_schedule_installment_positive check (installment_no>0),
  constraint layaway_schedule_amounts check (principal_amount>=0 and interest_amount>=0 and total_amount>=0 and paid_amount_projection>=0),
  constraint layaway_schedule_status check (status in ('SCHEDULED','PARTIALLY_PAID','PAID','CANCELLED')),
  constraint layaway_schedule_contract_installment_uq unique(layaway_contract_id,installment_no)
);

create table sales.external_financing_requests (
  id uuid primary key default gen_random_uuid(),
  sales_order_id uuid not null references sales.sales_orders(id) on delete restrict,
  provider_connection_id uuid not null,
  external_request_id text,
  status text not null default 'DRAFT',
  requested_amount numeric(20,4) not null,
  currency_code text not null references platform.currencies(code),
  requested_at timestamptz not null default now(),
  decided_at timestamptz,
  decision_code text,
  approved_amount numeric(20,4),
  external_payload_ref text,
  idempotency_key text not null,
  created_at timestamptz not null default now(),
  created_by uuid references iam.users(id),
  constraint external_financing_status check (status in ('DRAFT','SUBMITTED','PENDING','APPROVED','REJECTED','CANCELLED','ERROR')),
  constraint external_financing_amounts check (requested_amount>=0 and coalesce(approved_amount,0)>=0),
  constraint external_financing_external_id_nonempty check (external_request_id is null or btrim(external_request_id)<>''),
  constraint external_financing_idempotency_nonempty check (btrim(idempotency_key)<>''),
  constraint external_financing_idempotency_uq unique(provider_connection_id,idempotency_key)
);
create unique index external_financing_provider_external_uq
  on sales.external_financing_requests(provider_connection_id,external_request_id)
  where external_request_id is not null;
comment on column sales.external_financing_requests.provider_connection_id is 'Contract reference to Integrations provider connection; no local Integrations placeholder SoR is created.';
comment on column sales.external_financing_requests.external_payload_ref is 'Protected reference only; provider payload/secrets are not stored in Sales.';

create table sales.fulfillments (
  id uuid primary key default gen_random_uuid(),
  sales_order_id uuid not null references sales.sales_orders(id) on delete restrict,
  fulfillment_number text not null,
  fulfillment_type text not null,
  status text not null default 'REQUESTED',
  warehouse_id uuid references inventory.warehouses(id),
  logistics_operation_ref text,
  requested_at timestamptz not null default now(),
  ready_at timestamptz,
  confirmed_at timestamptz,
  confirmed_by uuid references iam.users(id),
  cancelled_at timestamptz,
  inventory_movement_id uuid references inventory.stock_movements(id),
  idempotency_key text not null,
  created_at timestamptz not null default now(),
  created_by uuid references iam.users(id),
  updated_at timestamptz not null default now(),
  updated_by uuid references iam.users(id),
  constraint fulfillments_number_nonempty check (btrim(fulfillment_number)<>''),
  constraint fulfillments_type check (fulfillment_type in ('PICKUP','INTERNAL_DELIVERY','MBX','EXTERNAL_CARRIER')),
  constraint fulfillments_status check (status in ('REQUESTED','RESERVED','READY','DISPATCHED','COMPLETED','CANCELLED')),
  constraint fulfillments_idempotency_nonempty check (btrim(idempotency_key)<>''),
  constraint fulfillments_order_number_uq unique(sales_order_id,fulfillment_number),
  constraint fulfillments_order_idempotency_uq unique(sales_order_id,idempotency_key)
);

create table sales.fulfillment_lines (
  id uuid primary key default gen_random_uuid(),
  fulfillment_id uuid not null references sales.fulfillments(id) on delete restrict,
  sales_order_line_id uuid not null references sales.sales_order_lines(id) on delete restrict,
  product_id uuid not null references inventory.products(id),
  warehouse_id uuid not null references inventory.warehouses(id),
  quantity numeric(20,4) not null,
  reservation_line_id uuid references inventory.reservation_lines(id),
  serial_id uuid references inventory.serials(id),
  lot_id uuid references inventory.lots(id),
  inventory_movement_line_id uuid references inventory.stock_movement_lines(id),
  status text not null default 'PENDING',
  created_at timestamptz not null default now(),
  created_by uuid references iam.users(id),
  constraint fulfillment_lines_quantity_positive check (quantity>0),
  constraint fulfillment_lines_serial_quantity check (serial_id is null or quantity=1),
  constraint fulfillment_lines_status_nonempty check (btrim(status)<>''),
  constraint fulfillment_lines_fulfillment_order_line_serial_uq unique(fulfillment_id,sales_order_line_id,serial_id)
);

alter table sales.sales_orders
  add constraint sales_orders_layaway_contract_fk
    foreign key (layaway_contract_id) references sales.layaway_contracts(id) on delete restrict,
  add constraint sales_orders_external_financing_request_fk
    foreign key (external_financing_request_id) references sales.external_financing_requests(id) on delete restrict;

create index layaway_contracts_party_status_idx on sales.layaway_contracts(party_id,status,created_at desc);
create index layaway_schedule_due_status_idx on sales.layaway_schedule(due_date,status);
create index external_financing_order_status_idx on sales.external_financing_requests(sales_order_id,status,requested_at desc);
create index fulfillments_order_status_idx on sales.fulfillments(sales_order_id,status,requested_at desc);
create index fulfillments_warehouse_status_idx on sales.fulfillments(warehouse_id,status) where warehouse_id is not null;
create index fulfillment_lines_order_line_idx on sales.fulfillment_lines(sales_order_line_id);
create index fulfillment_lines_product_warehouse_idx on sales.fulfillment_lines(product_id,warehouse_id);
create index fulfillment_lines_reservation_line_idx on sales.fulfillment_lines(reservation_line_id) where reservation_line_id is not null;
create index fulfillment_lines_inventory_movement_line_idx on sales.fulfillment_lines(inventory_movement_line_id) where inventory_movement_line_id is not null;
