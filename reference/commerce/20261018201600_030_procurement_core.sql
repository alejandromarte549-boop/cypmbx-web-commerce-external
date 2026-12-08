-- CYPMBX FASE 4 — Procurement canonical supplier + sourcing model

create schema if not exists procurement;
revoke all on schema procurement from public, anon, authenticated;
grant usage on schema procurement to app_api, app_worker, app_readonly;
grant usage, create on schema procurement to app_migrator;

create table procurement.suppliers (
  id uuid primary key default gen_random_uuid(),
  business_unit_id uuid not null references platform.business_units(id) on delete restrict,
  party_id uuid not null references customer.parties(id) on delete restrict,
  supplier_code text not null,
  status text not null default 'ACTIVE',
  payment_terms_days int not null default 0,
  default_payment_mode text not null default 'CASH',
  preferred boolean not null default false,
  risk_flag boolean not null default false,
  notes text,
  created_at timestamptz not null default now(), created_by uuid references iam.users(id) on delete restrict,
  updated_at timestamptz, updated_by uuid references iam.users(id) on delete restrict,
  version_no bigint not null default 1,
  constraint suppliers_code_nonempty check (btrim(supplier_code)<>''),
  constraint suppliers_status check (status in ('ACTIVE','INACTIVE','BLOCKED')),
  constraint suppliers_terms check (payment_terms_days>=0),
  constraint suppliers_payment_mode check (default_payment_mode in ('CASH','CREDIT','CONSIGNMENT')),
  unique(business_unit_id,supplier_code),
  unique(business_unit_id,party_id)
);
create index procurement_suppliers_party_idx on procurement.suppliers(party_id);
create index procurement_suppliers_bu_status_idx on procurement.suppliers(business_unit_id,status);

create table procurement.supplier_products (
  id uuid primary key default gen_random_uuid(),
  supplier_id uuid not null references procurement.suppliers(id) on delete restrict,
  product_id uuid not null references inventory.products(id) on delete restrict,
  supplier_sku text,
  status text not null default 'ACTIVE',
  min_order_qty numeric(20,6) not null default 0,
  order_multiple numeric(20,6) not null default 1,
  lead_time_days int,
  availability_status text not null default 'AVAILABLE',
  warranty_terms text,
  performance_cache jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(), created_by uuid references iam.users(id) on delete restrict,
  updated_at timestamptz, updated_by uuid references iam.users(id) on delete restrict,
  version_no bigint not null default 1,
  constraint supplier_products_status check (status in ('ACTIVE','INACTIVE')),
  constraint supplier_products_min_qty check (min_order_qty>=0),
  constraint supplier_products_multiple check (order_multiple>0),
  constraint supplier_products_lead check (lead_time_days is null or lead_time_days>=0),
  constraint supplier_products_availability check (availability_status in ('AVAILABLE','ON_ORDER','OUT_OF_STOCK','UNAVAILABLE')),
  unique(supplier_id,product_id)
);
create index procurement_supplier_products_product_status_idx on procurement.supplier_products(product_id,status);
create index procurement_supplier_products_supplier_status_idx on procurement.supplier_products(supplier_id,status);

create table procurement.supplier_quotations (
  id uuid primary key default gen_random_uuid(),
  supplier_id uuid not null references procurement.suppliers(id) on delete restrict,
  quotation_number text,
  quoted_at timestamptz not null,
  valid_until timestamptz,
  currency_code char(3) not null references platform.currencies(code) on delete restrict,
  purchase_mode text not null,
  status text not null default 'DRAFT',
  source_type text not null default 'MANUAL',
  document_file_id uuid references documents.files(id) on delete restrict,
  created_at timestamptz not null default now(), created_by uuid references iam.users(id) on delete restrict,
  constraint supplier_quotations_dates check (valid_until is null or valid_until>=quoted_at),
  constraint supplier_quotations_mode check (purchase_mode in ('CASH','CREDIT','CONSIGNMENT')),
  constraint supplier_quotations_status check (status in ('DRAFT','RECEIVED','ACCEPTED','REJECTED','EXPIRED','CANCELLED')),
  constraint supplier_quotations_source check (source_type in ('MANUAL','SUPPLIER_OFFER','IMPORT','NEGOTIATION','SYSTEM'))
);
create unique index procurement_supplier_quotation_number_uq on procurement.supplier_quotations(supplier_id,quotation_number) where quotation_number is not null;
create index procurement_supplier_quotations_status_idx on procurement.supplier_quotations(supplier_id,status,quoted_at desc);

create table procurement.supplier_quotation_lines (
  id uuid primary key default gen_random_uuid(),
  supplier_quotation_id uuid not null references procurement.supplier_quotations(id) on delete restrict,
  line_no int not null,
  supplier_product_id uuid references procurement.supplier_products(id) on delete restrict,
  product_id uuid not null references inventory.products(id) on delete restrict,
  unit_cost numeric(20,4) not null,
  min_qty numeric(20,6) not null default 0,
  lead_time_days int,
  availability_status text not null default 'AVAILABLE',
  notes text,
  constraint supplier_quotation_lines_line check (line_no>0),
  constraint supplier_quotation_lines_cost check (unit_cost>=0),
  constraint supplier_quotation_lines_qty check (min_qty>=0),
  constraint supplier_quotation_lines_lead check (lead_time_days is null or lead_time_days>=0),
  constraint supplier_quotation_lines_availability check (availability_status in ('AVAILABLE','ON_ORDER','OUT_OF_STOCK','UNAVAILABLE')),
  unique(supplier_quotation_id,line_no)
);
create index procurement_supplier_quote_lines_product_idx on procurement.supplier_quotation_lines(product_id);
create index procurement_supplier_quote_lines_supplier_product_idx on procurement.supplier_quotation_lines(supplier_product_id);

create table procurement.supplier_price_tiers (
  id uuid primary key default gen_random_uuid(),
  supplier_quotation_line_id uuid not null references procurement.supplier_quotation_lines(id) on delete restrict,
  quantity_from numeric(20,6) not null,
  quantity_to numeric(20,6),
  unit_cost numeric(20,4) not null,
  status text not null default 'ACTIVE',
  constraint supplier_price_tiers_from check (quantity_from>0),
  constraint supplier_price_tiers_to check (quantity_to is null or quantity_to>=quantity_from),
  constraint supplier_price_tiers_cost check (unit_cost>=0),
  constraint supplier_price_tiers_status check (status in ('ACTIVE','INACTIVE')),
  unique(supplier_quotation_line_id,quantity_from)
);
create index procurement_supplier_price_tiers_line_idx on procurement.supplier_price_tiers(supplier_quotation_line_id,status,quantity_from);

create table procurement.purchase_recommendations (
  id uuid primary key default gen_random_uuid(),
  business_unit_id uuid not null references platform.business_units(id) on delete restrict,
  product_id uuid not null references inventory.products(id) on delete restrict,
  warehouse_id uuid references inventory.warehouses(id) on delete restrict,
  recommendation_type text not null,
  recommended_qty numeric(20,6) not null,
  target_unit_cost numeric(20,4),
  recommended_supplier_id uuid references procurement.suppliers(id) on delete restrict,
  status text not null default 'NEW',
  snapshot_data jsonb not null default '{}'::jsonb,
  generated_at timestamptz not null default now(),
  reviewed_at timestamptz, reviewed_by uuid references iam.users(id) on delete restrict,
  expires_at timestamptz,
  source_model_version text not null,
  version_no bigint not null default 1,
  constraint purchase_recommendations_type_nonempty check (btrim(recommendation_type)<>''),
  constraint purchase_recommendations_qty check (recommended_qty>=0),
  constraint purchase_recommendations_cost check (target_unit_cost is null or target_unit_cost>=0),
  constraint purchase_recommendations_status check (status in ('NEW','REVIEWED','APPROVED','REJECTED','EXECUTED','EXPIRED')),
  constraint purchase_recommendations_dates check (expires_at is null or expires_at>=generated_at)
);
create index procurement_purchase_recommendations_bu_status_idx on procurement.purchase_recommendations(business_unit_id,status,generated_at desc);
create index procurement_purchase_recommendations_product_idx on procurement.purchase_recommendations(product_id,status);

create table procurement.sourcing_runs (
  id uuid primary key default gen_random_uuid(),
  business_unit_id uuid not null references platform.business_units(id) on delete restrict,
  run_type text not null,
  status text not null default 'RUNNING',
  started_at timestamptz not null default now(),
  completed_at timestamptz,
  triggered_by uuid references iam.users(id) on delete restrict,
  input_snapshot jsonb not null default '{}'::jsonb,
  result_summary jsonb,
  idempotency_key text,
  constraint sourcing_runs_type check (run_type in ('RECOMMENDATION','WEEKLY_CONSIGNMENT','WEEKLY_CREDIT','NO_SUPPLIER','MANUAL')),
  constraint sourcing_runs_status check (status in ('RUNNING','COMPLETED','FAILED','CANCELLED')),
  constraint sourcing_runs_dates check (completed_at is null or completed_at>=started_at)
);
create unique index procurement_sourcing_runs_idempotency_uq on procurement.sourcing_runs(business_unit_id,idempotency_key) where idempotency_key is not null;
create index procurement_sourcing_runs_bu_status_idx on procurement.sourcing_runs(business_unit_id,status,started_at desc);

create table procurement.sourcing_candidates (
  id uuid primary key default gen_random_uuid(),
  sourcing_run_id uuid not null references procurement.sourcing_runs(id) on delete restrict,
  purchase_recommendation_id uuid references procurement.purchase_recommendations(id) on delete restrict,
  product_id uuid not null references inventory.products(id) on delete restrict,
  supplier_id uuid not null references procurement.suppliers(id) on delete restrict,
  supplier_product_id uuid not null references procurement.supplier_products(id) on delete restrict,
  quoted_unit_cost numeric(20,4), viable_unit_cost numeric(20,4), suggested_qty numeric(20,6),
  lead_time_days int,
  availability_status text not null,
  purchase_mode text not null,
  performance_score numeric(6,2), confidence_pct numeric(6,2), recommendation_score numeric(6,2),
  candidate_rank int,
  snapshot_data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  constraint sourcing_candidates_costs check ((quoted_unit_cost is null or quoted_unit_cost>=0) and (viable_unit_cost is null or viable_unit_cost>=0)),
  constraint sourcing_candidates_qty check (suggested_qty is null or suggested_qty>=0),
  constraint sourcing_candidates_lead check (lead_time_days is null or lead_time_days>=0),
  constraint sourcing_candidates_availability check (availability_status in ('AVAILABLE','ON_ORDER','OUT_OF_STOCK','UNAVAILABLE')),
  constraint sourcing_candidates_mode check (purchase_mode in ('CASH','CREDIT','CONSIGNMENT')),
  constraint sourcing_candidates_scores check ((performance_score is null or performance_score between 0 and 100) and (confidence_pct is null or confidence_pct between 0 and 100) and (recommendation_score is null or recommendation_score between 0 and 100)),
  constraint sourcing_candidates_rank check (candidate_rank is null or candidate_rank>0),
  unique(sourcing_run_id,product_id,supplier_id)
);
create index procurement_sourcing_candidates_run_rank_idx on procurement.sourcing_candidates(sourcing_run_id,product_id,candidate_rank);

create table procurement.sourcing_allocations (
  id uuid primary key default gen_random_uuid(),
  sourcing_run_id uuid not null references procurement.sourcing_runs(id) on delete restrict,
  purchase_recommendation_id uuid references procurement.purchase_recommendations(id) on delete restrict,
  product_id uuid not null references inventory.products(id) on delete restrict,
  supplier_id uuid not null references procurement.suppliers(id) on delete restrict,
  supplier_product_id uuid not null references procurement.supplier_products(id) on delete restrict,
  allocation_rank int not null,
  allocated_qty numeric(20,6) not null,
  effective_unit_cost numeric(20,4) not null,
  total_cost numeric(20,4) not null,
  purchase_mode text not null,
  score_snapshots jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(), created_by uuid references iam.users(id) on delete restrict,
  constraint sourcing_allocations_rank check (allocation_rank>0),
  constraint sourcing_allocations_qty check (allocated_qty>0),
  constraint sourcing_allocations_costs check (effective_unit_cost>=0 and total_cost>=0),
  constraint sourcing_allocations_mode check (purchase_mode in ('CASH','CREDIT','CONSIGNMENT')),
  unique(sourcing_run_id,product_id,allocation_rank)
);
create index procurement_sourcing_allocations_supplier_idx on procurement.sourcing_allocations(supplier_id,product_id);

create table procurement.sourcing_recalculation_passes (
  id uuid primary key default gen_random_uuid(),
  sourcing_run_id uuid not null references procurement.sourcing_runs(id) on delete restrict,
  purchase_recommendation_id uuid references procurement.purchase_recommendations(id) on delete restrict,
  product_id uuid not null references inventory.products(id) on delete restrict,
  pass_no smallint not null,
  quantity_input numeric(20,6) not null,
  quantity_output numeric(20,6) not null,
  effective_unit_cost numeric(20,4),
  lead_time_days int,
  reason text,
  created_at timestamptz not null default now(), created_by uuid references iam.users(id) on delete restrict,
  constraint sourcing_recalc_pass check (pass_no between 1 and 3),
  constraint sourcing_recalc_qty check (quantity_input>=0 and quantity_output>=0),
  constraint sourcing_recalc_cost check (effective_unit_cost is null or effective_unit_cost>=0),
  constraint sourcing_recalc_lead check (lead_time_days is null or lead_time_days>=0),
  unique(sourcing_run_id,product_id,pass_no)
);

create table procurement.approval_policies (
  id uuid primary key default gen_random_uuid(),
  business_unit_id uuid not null references platform.business_units(id) on delete restrict,
  policy_code text not null,
  currency_code char(3) not null references platform.currencies(code) on delete restrict,
  min_amount numeric(20,4) not null,
  max_amount numeric(20,4),
  required_permission_code text not null,
  required_approvals int not null default 1,
  segregation_required boolean not null default false,
  status text not null default 'ACTIVE',
  valid_from timestamptz not null default now(), valid_to timestamptz,
  version_no bigint not null default 1,
  created_at timestamptz not null default now(), created_by uuid references iam.users(id) on delete restrict,
  updated_at timestamptz, updated_by uuid references iam.users(id) on delete restrict,
  constraint approval_policies_code_nonempty check (btrim(policy_code)<>''),
  constraint approval_policies_amounts check (min_amount>=0 and (max_amount is null or max_amount>=min_amount)),
  constraint approval_policies_approvals check (required_approvals>=1),
  constraint approval_policies_status check (status in ('ACTIVE','INACTIVE','RETIRED')),
  constraint approval_policies_dates check (valid_to is null or valid_to>valid_from),
  unique(business_unit_id,policy_code,version_no)
);
create index procurement_approval_policies_lookup_idx on procurement.approval_policies(business_unit_id,currency_code,status,valid_from,valid_to);
