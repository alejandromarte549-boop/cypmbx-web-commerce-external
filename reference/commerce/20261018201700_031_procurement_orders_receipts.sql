-- CYPMBX FASE 4 — Procurement purchase orders, receipts, incidents, warranties, performance, consignment

create table procurement.purchase_orders (
  id uuid primary key default gen_random_uuid(),
  legal_entity_id uuid not null references platform.legal_entities(id) on delete restrict,
  business_unit_id uuid not null references platform.business_units(id) on delete restrict,
  supplier_id uuid not null references procurement.suppliers(id) on delete restrict,
  destination_warehouse_id uuid not null references inventory.warehouses(id) on delete restrict,
  order_number text not null,
  order_date date not null,
  expected_date date,
  currency_code char(3) not null references platform.currencies(code) on delete restrict,
  payment_mode text not null,
  status text not null default 'DRAFT',
  subtotal numeric(20,4) not null default 0,
  discount_amount numeric(20,4) not null default 0,
  tax_amount numeric(20,4) not null default 0,
  total numeric(20,4) not null default 0,
  payment_terms_snapshot jsonb not null default '{}'::jsonb,
  source_recommendation_id uuid references procurement.purchase_recommendations(id) on delete restrict,
  idempotency_key text not null,
  submitted_at timestamptz, submitted_by uuid references iam.users(id) on delete restrict,
  approved_at timestamptz,
  closed_at timestamptz,
  created_at timestamptz not null default now(), created_by uuid references iam.users(id) on delete restrict,
  updated_at timestamptz, updated_by uuid references iam.users(id) on delete restrict,
  version_no bigint not null default 1,
  constraint purchase_orders_number_nonempty check (btrim(order_number)<>''),
  constraint purchase_orders_idempotency_nonempty check (btrim(idempotency_key)<>''),
  constraint purchase_orders_dates check (expected_date is null or expected_date>=order_date),
  constraint purchase_orders_mode check (payment_mode in ('CASH','CREDIT','CONSIGNMENT')),
  constraint purchase_orders_status check (status in ('DRAFT','SUBMITTED','APPROVED','PARTIALLY_RECEIVED','RECEIVED','CANCELLED','CLOSED')),
  constraint purchase_orders_amounts check (subtotal>=0 and discount_amount>=0 and tax_amount>=0 and total>=0),
  unique(business_unit_id,order_number),
  unique(business_unit_id,idempotency_key)
);
create index procurement_purchase_orders_supplier_status_idx on procurement.purchase_orders(supplier_id,status,order_date desc);
create index procurement_purchase_orders_bu_status_idx on procurement.purchase_orders(business_unit_id,status,order_date desc);
create index procurement_purchase_orders_warehouse_status_idx on procurement.purchase_orders(destination_warehouse_id,status);

create table procurement.purchase_order_lines (
  id uuid primary key default gen_random_uuid(),
  purchase_order_id uuid not null references procurement.purchase_orders(id) on delete restrict,
  line_no int not null,
  product_id uuid not null references inventory.products(id) on delete restrict,
  supplier_product_id uuid references procurement.supplier_products(id) on delete restrict,
  quantity_ordered numeric(20,6) not null,
  unit_cost numeric(20,4) not null,
  discount_amount numeric(20,4) not null default 0,
  tax_amount numeric(20,4) not null default 0,
  promised_lead_days int,
  description_snapshot text not null,
  metadata jsonb not null default '{}'::jsonb,
  constraint purchase_order_lines_line check (line_no>0),
  constraint purchase_order_lines_qty check (quantity_ordered>0),
  constraint purchase_order_lines_amounts check (unit_cost>=0 and discount_amount>=0 and tax_amount>=0),
  constraint purchase_order_lines_lead check (promised_lead_days is null or promised_lead_days>=0),
  constraint purchase_order_lines_description check (btrim(description_snapshot)<>''),
  unique(purchase_order_id,line_no)
);
create index procurement_po_lines_product_idx on procurement.purchase_order_lines(product_id);
create index procurement_po_lines_supplier_product_idx on procurement.purchase_order_lines(supplier_product_id);

create table procurement.purchase_order_approvals (
  id uuid primary key default gen_random_uuid(),
  purchase_order_id uuid not null references procurement.purchase_orders(id) on delete restrict,
  policy_id uuid not null references procurement.approval_policies(id) on delete restrict,
  approval_level int not null,
  decision text not null,
  decided_by uuid not null references iam.users(id) on delete restrict,
  decided_at timestamptz not null default now(),
  reason text,
  snapshot_amount numeric(20,4) not null,
  currency_code char(3) not null references platform.currencies(code) on delete restrict,
  constraint purchase_order_approvals_level check (approval_level>0),
  constraint purchase_order_approvals_decision check (decision in ('APPROVED','REJECTED')),
  constraint purchase_order_approvals_amount check (snapshot_amount>=0),
  unique(purchase_order_id,approval_level,decided_by)
);
create index procurement_po_approvals_order_idx on procurement.purchase_order_approvals(purchase_order_id,decided_at);

create table procurement.goods_receipts (
  id uuid primary key default gen_random_uuid(),
  purchase_order_id uuid not null references procurement.purchase_orders(id) on delete restrict,
  warehouse_id uuid not null references inventory.warehouses(id) on delete restrict,
  receipt_number text not null,
  status text not null default 'DRAFT',
  received_at timestamptz not null default now(),
  received_by uuid not null references iam.users(id) on delete restrict,
  confirmed_at timestamptz, confirmed_by uuid references iam.users(id) on delete restrict,
  inventory_movement_id uuid unique references inventory.stock_movements(id) on delete restrict,
  idempotency_key text not null,
  notes text,
  created_at timestamptz not null default now(), created_by uuid references iam.users(id) on delete restrict,
  updated_at timestamptz, updated_by uuid references iam.users(id) on delete restrict,
  version_no bigint not null default 1,
  constraint goods_receipts_number_nonempty check (btrim(receipt_number)<>''),
  constraint goods_receipts_idempotency_nonempty check (btrim(idempotency_key)<>''),
  constraint goods_receipts_status check (status in ('DRAFT','CONFIRMED','CANCELLED','REVERSED')),
  constraint goods_receipts_confirmed_shape check (status<>'CONFIRMED' or (confirmed_at is not null and confirmed_by is not null and inventory_movement_id is not null)),
  unique(purchase_order_id,receipt_number),
  unique(purchase_order_id,idempotency_key)
);
create index procurement_goods_receipts_order_status_idx on procurement.goods_receipts(purchase_order_id,status,received_at desc);
create index procurement_goods_receipts_warehouse_status_idx on procurement.goods_receipts(warehouse_id,status);

create table procurement.goods_receipt_lines (
  id uuid primary key default gen_random_uuid(),
  goods_receipt_id uuid not null references procurement.goods_receipts(id) on delete restrict,
  purchase_order_line_id uuid not null references procurement.purchase_order_lines(id) on delete restrict,
  product_id uuid not null references inventory.products(id) on delete restrict,
  lot_id uuid references inventory.lots(id) on delete restrict,
  quantity_received numeric(20,6) not null,
  unit_cost_snapshot numeric(20,4) not null,
  promised_lead_snapshot int,
  actual_lead_days int,
  line_no int not null,
  metadata jsonb not null default '{}'::jsonb,
  constraint goods_receipt_lines_line check (line_no>0),
  constraint goods_receipt_lines_qty check (quantity_received>0),
  constraint goods_receipt_lines_cost check (unit_cost_snapshot>=0),
  constraint goods_receipt_lines_promised_lead check (promised_lead_snapshot is null or promised_lead_snapshot>=0),
  constraint goods_receipt_lines_actual_lead check (actual_lead_days is null or actual_lead_days>=0),
  unique(goods_receipt_id,line_no)
);
create index procurement_goods_receipt_lines_po_line_idx on procurement.goods_receipt_lines(purchase_order_line_id);
create index procurement_goods_receipt_lines_product_idx on procurement.goods_receipt_lines(product_id);

create table procurement.supplier_incident_types (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  name text not null,
  default_impact text not null,
  active boolean not null default true,
  created_at timestamptz not null default now(), created_by uuid references iam.users(id) on delete restrict,
  updated_at timestamptz, updated_by uuid references iam.users(id) on delete restrict,
  constraint supplier_incident_types_code check (btrim(code)<>''),
  constraint supplier_incident_types_name check (btrim(name)<>''),
  constraint supplier_incident_types_impact check (default_impact in ('LOW','MEDIUM','HIGH','CRITICAL','POSITIVE'))
);

create table procurement.supplier_incidents (
  id uuid primary key default gen_random_uuid(),
  supplier_id uuid not null references procurement.suppliers(id) on delete restrict,
  supplier_product_id uuid references procurement.supplier_products(id) on delete restrict,
  type_id uuid not null references procurement.supplier_incident_types(id) on delete restrict,
  purchase_order_id uuid references procurement.purchase_orders(id) on delete restrict,
  goods_receipt_id uuid references procurement.goods_receipts(id) on delete restrict,
  product_id uuid references inventory.products(id) on delete restrict,
  severity text not null,
  impact text not null,
  status text not null default 'OPEN',
  incident_at timestamptz not null,
  resolved_at timestamptz,
  closed_at timestamptz,
  description text not null,
  resolution text,
  evidence_file_id uuid references documents.files(id) on delete restrict,
  created_at timestamptz not null default now(), created_by uuid references iam.users(id) on delete restrict,
  updated_at timestamptz, updated_by uuid references iam.users(id) on delete restrict,
  version_no bigint not null default 1,
  constraint supplier_incidents_severity check (severity in ('LOW','MEDIUM','HIGH','CRITICAL')),
  constraint supplier_incidents_impact check (impact in ('LOW','MEDIUM','HIGH','CRITICAL','POSITIVE')),
  constraint supplier_incidents_status check (status in ('OPEN','IN_PROGRESS','RESOLVED','CANCELLED')),
  constraint supplier_incidents_description check (btrim(description)<>''),
  constraint supplier_incidents_dates check ((resolved_at is null or resolved_at>=incident_at) and (closed_at is null or closed_at>=incident_at))
);
create index procurement_supplier_incidents_supplier_status_idx on procurement.supplier_incidents(supplier_id,status,incident_at desc);
create index procurement_supplier_incidents_receipt_idx on procurement.supplier_incidents(goods_receipt_id);

create table procurement.supplier_warranty_cases (
  id uuid primary key default gen_random_uuid(),
  supplier_id uuid not null references procurement.suppliers(id) on delete restrict,
  supplier_product_id uuid references procurement.supplier_products(id) on delete restrict,
  product_id uuid not null references inventory.products(id) on delete restrict,
  serial_id uuid references inventory.serials(id) on delete restrict,
  source_after_sales_case_id uuid,
  status text not null default 'OPEN',
  opened_at timestamptz not null default now(),
  supplier_response_days_snapshot int,
  resolved_at timestamptz,
  closed_at timestamptz,
  resolution_type text,
  notes text,
  created_at timestamptz not null default now(), created_by uuid references iam.users(id) on delete restrict,
  updated_at timestamptz, updated_by uuid references iam.users(id) on delete restrict,
  version_no bigint not null default 1,
  constraint supplier_warranty_status check (status in ('OPEN','PENDING_SUPPLIER','IN_REVIEW','RESOLVED','REJECTED','CANCELLED')),
  constraint supplier_warranty_response_days check (supplier_response_days_snapshot is null or supplier_response_days_snapshot>=0),
  constraint supplier_warranty_dates check ((resolved_at is null or resolved_at>=opened_at) and (closed_at is null or closed_at>=opened_at))
);
create index procurement_supplier_warranty_supplier_status_idx on procurement.supplier_warranty_cases(supplier_id,status,opened_at desc);
create index procurement_supplier_warranty_serial_idx on procurement.supplier_warranty_cases(serial_id);

create table procurement.supplier_warranty_events (
  id uuid primary key default gen_random_uuid(),
  supplier_warranty_case_id uuid not null references procurement.supplier_warranty_cases(id) on delete restrict,
  event_type text not null,
  occurred_at timestamptz not null default now(),
  actor_id uuid references iam.users(id) on delete restrict,
  details jsonb not null default '{}'::jsonb,
  evidence_file_id uuid references documents.files(id) on delete restrict
);
create index procurement_supplier_warranty_events_case_idx on procurement.supplier_warranty_events(supplier_warranty_case_id,occurred_at);

create table procurement.supplier_performance_snapshots (
  id uuid primary key default gen_random_uuid(),
  supplier_id uuid not null references procurement.suppliers(id) on delete restrict,
  supplier_product_id uuid references procurement.supplier_products(id) on delete restrict,
  product_id uuid references inventory.products(id) on delete restrict,
  period_start date not null,
  period_end date not null,
  on_time_rate numeric(8,6), fill_rate numeric(8,6), defect_rate numeric(8,6),
  lead_score numeric(6,2), warranty_score numeric(6,2), incident_score numeric(6,2), adjusted_score numeric(6,2), confidence_pct numeric(6,2),
  supplier_rank int,
  evidence_count int not null default 0,
  model_version text not null,
  created_at timestamptz not null default now(), created_by uuid references iam.users(id) on delete restrict,
  constraint supplier_performance_dates check (period_end>=period_start),
  constraint supplier_performance_rates check ((on_time_rate is null or on_time_rate between 0 and 1) and (fill_rate is null or fill_rate between 0 and 1) and (defect_rate is null or defect_rate between 0 and 1)),
  constraint supplier_performance_scores check ((lead_score is null or lead_score between 0 and 100) and (warranty_score is null or warranty_score between 0 and 100) and (incident_score is null or incident_score between 0 and 100) and (adjusted_score is null or adjusted_score between 0 and 100) and (confidence_pct is null or confidence_pct between 0 and 100)),
  constraint supplier_performance_rank check (supplier_rank is null or supplier_rank>0),
  constraint supplier_performance_evidence check (evidence_count>=0)
);
create unique index procurement_supplier_performance_scope_uq on procurement.supplier_performance_snapshots(supplier_id,coalesce(supplier_product_id,'00000000-0000-0000-0000-000000000000'::uuid),coalesce(product_id,'00000000-0000-0000-0000-000000000000'::uuid),period_start,period_end);
create index procurement_supplier_performance_supplier_period_idx on procurement.supplier_performance_snapshots(supplier_id,period_end desc);

create table procurement.consignment_contracts (
  id uuid primary key default gen_random_uuid(),
  supplier_id uuid not null references procurement.suppliers(id) on delete restrict,
  contract_code text not null,
  status text not null default 'DRAFT',
  effective_from date not null,
  effective_to date,
  settlement_frequency text not null,
  currency_code char(3) not null references platform.currencies(code) on delete restrict,
  document_file_id uuid references documents.files(id) on delete restrict,
  terms_snapshot jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(), created_by uuid references iam.users(id) on delete restrict,
  updated_at timestamptz, updated_by uuid references iam.users(id) on delete restrict,
  version_no bigint not null default 1,
  constraint consignment_contracts_code check (btrim(contract_code)<>''),
  constraint consignment_contracts_status check (status in ('DRAFT','ACTIVE','SUSPENDED','CLOSED')),
  constraint consignment_contracts_dates check (effective_to is null or effective_to>=effective_from),
  constraint consignment_contracts_frequency check (settlement_frequency in ('WEEKLY','BIWEEKLY','MONTHLY','ON_DEMAND')),
  unique(supplier_id,contract_code)
);
create index procurement_consignment_contracts_supplier_status_idx on procurement.consignment_contracts(supplier_id,status);

create table procurement.consignment_settlement_items (
  id uuid primary key default gen_random_uuid(),
  consignment_contract_id uuid not null references procurement.consignment_contracts(id) on delete restrict,
  supplier_id uuid not null references procurement.suppliers(id) on delete restrict,
  product_id uuid not null references inventory.products(id) on delete restrict,
  serial_id uuid references inventory.serials(id) on delete restrict,
  source_sales_order_id uuid not null,
  source_invoice_id uuid,
  sold_at timestamptz not null,
  contractual_unit_cost numeric(20,4) not null,
  currency_code char(3) not null references platform.currencies(code) on delete restrict,
  finance_payable_ref uuid,
  status text not null default 'PENDING_FINANCE',
  created_at timestamptz not null default now(),
  created_by uuid references iam.users(id) on delete restrict,
  constraint consignment_items_cost check (contractual_unit_cost>=0),
  constraint consignment_items_status check (status in ('PENDING_FINANCE','POSTED_TO_FINANCE','CANCELLED','REVERSED'))
);
create unique index procurement_consignment_serial_order_uq on procurement.consignment_settlement_items(consignment_contract_id,serial_id,source_sales_order_id) where serial_id is not null;
create index procurement_consignment_items_supplier_status_idx on procurement.consignment_settlement_items(supplier_id,status,sold_at desc);
create index procurement_consignment_items_sales_order_idx on procurement.consignment_settlement_items(source_sales_order_id);
