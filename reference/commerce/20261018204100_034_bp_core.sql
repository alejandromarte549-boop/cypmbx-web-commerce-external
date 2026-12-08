-- CYPMBX FASE 4 — BP / Pricing core

create schema if not exists bp;
revoke all on schema bp from public,anon,authenticated;
grant usage on schema bp to app_api,app_worker;

create table bp.profiles (
  id uuid primary key default gen_random_uuid(),
  business_unit_id uuid not null references platform.business_units(id),
  code text not null,
  name text not null,
  status text not null default 'ACTIVE',
  current_profile_version_id uuid,
  created_at timestamptz not null default now(),
  created_by uuid references iam.users(id),
  updated_at timestamptz not null default now(),
  updated_by uuid references iam.users(id),
  constraint bp_profiles_code_nonempty check (btrim(code)<>''),
  constraint bp_profiles_name_nonempty check (btrim(name)<>''),
  constraint bp_profiles_status check (status in ('ACTIVE','INACTIVE','RETIRED')),
  constraint bp_profiles_business_code_uq unique(business_unit_id,code)
);

create table bp.profile_versions (
  id uuid primary key default gen_random_uuid(),
  profile_id uuid not null references bp.profiles(id),
  version_no integer not null,
  status text not null default 'DRAFT',
  opening_pct numeric(12,8) not null,
  closing_pct numeric(12,8) not null,
  rounding_mode text not null default 'CEILING',
  rounding_increment numeric(20,4) not null default 1,
  valid_from timestamptz not null,
  valid_to timestamptz,
  rules_json jsonb not null default '{}'::jsonb,
  published_at timestamptz,
  published_by uuid references iam.users(id),
  created_at timestamptz not null default now(),
  created_by uuid references iam.users(id),
  constraint bp_profile_versions_version_positive check (version_no>0),
  constraint bp_profile_versions_status check (status in ('DRAFT','PUBLISHED','RETIRED')),
  constraint bp_profile_versions_opening check (opening_pct between 0 and 1),
  constraint bp_profile_versions_closing check (closing_pct between 0 and 1),
  constraint bp_profile_versions_opening_ge_closing check (opening_pct>=closing_pct),
  constraint bp_profile_versions_rounding_mode check (rounding_mode in ('CEILING','FLOOR','NEAREST','NONE')),
  constraint bp_profile_versions_increment check (rounding_increment>0),
  constraint bp_profile_versions_dates check (valid_to is null or valid_to>=valid_from),
  constraint bp_profile_versions_published_shape check (status<>'PUBLISHED' or (published_at is not null and published_by is not null)),
  constraint bp_profile_versions_profile_version_uq unique(profile_id,version_no)
);

alter table bp.profiles add constraint bp_profiles_current_version_fkey foreign key(current_profile_version_id) references bp.profile_versions(id);

create table bp.product_assignments (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references inventory.products(id),
  profile_id uuid not null references bp.profiles(id),
  profile_version_id uuid not null references bp.profile_versions(id),
  cost_version_id uuid not null references inventory.cost_versions(id),
  cost_snapshot numeric(20,4) not null,
  status text not null default 'NEW',
  valid_from timestamptz not null,
  valid_to timestamptz,
  assigned_by uuid references iam.users(id),
  created_at timestamptz not null default now(),
  created_by uuid references iam.users(id),
  updated_at timestamptz not null default now(),
  updated_by uuid references iam.users(id),
  version_no integer not null default 1,
  constraint bp_product_assignments_cost check (cost_snapshot>=0),
  constraint bp_product_assignments_status check (status in ('NEW','TESTING','EVALUATING','VALIDATED','REQUIRES_ADJUSTMENT','DISCONTINUED')),
  constraint bp_product_assignments_dates check (valid_to is null or valid_to>=valid_from),
  constraint bp_product_assignments_version check (version_no>0)
);
create unique index bp_product_assignments_current_uq on bp.product_assignments(product_id) where valid_to is null and status<>'DISCONTINUED';

create table bp.price_levels (
  id uuid primary key default gen_random_uuid(),
  product_assignment_id uuid not null references bp.product_assignments(id) on delete restrict,
  profile_version_id uuid not null references bp.profile_versions(id),
  price_level integer not null,
  percentage numeric(12,8) not null,
  raw_price numeric(20,4) not null,
  final_price numeric(20,4) not null,
  authority_required text not null,
  created_at timestamptz not null default now(),
  created_by uuid references iam.users(id),
  constraint bp_price_levels_level check (price_level between 1 and 10),
  constraint bp_price_levels_percentage check (percentage between 0 and 1),
  constraint bp_price_levels_prices check (raw_price>=0 and final_price>=0),
  constraint bp_price_levels_authority check (
    (price_level between 1 and 5 and authority_required='NONE') or
    (price_level between 6 and 8 and authority_required='LIDER') or
    (price_level between 9 and 10 and authority_required='GERENCIA')
  ),
  constraint bp_price_levels_assignment_level_uq unique(product_assignment_id,price_level)
);

create table bp.price_authorizations (
  id uuid primary key default gen_random_uuid(),
  business_unit_id uuid not null references platform.business_units(id),
  product_assignment_id uuid not null references bp.product_assignments(id),
  price_level_id uuid not null references bp.price_levels(id),
  seller_profile_id uuid,
  operation_type text not null,
  operation_ref text not null,
  requested_price numeric(20,4) not null,
  final_price numeric(20,4) not null,
  required_permission_code text not null,
  status text not null default 'REQUESTED',
  requested_at timestamptz not null default now(),
  requested_by uuid not null references iam.users(id),
  decided_at timestamptz,
  decided_by uuid references iam.users(id),
  expires_at timestamptz,
  used_at timestamptz,
  idempotency_key text not null,
  reason text,
  constraint bp_price_authorizations_prices check (requested_price>=0 and final_price>=0),
  constraint bp_price_authorizations_status check (status in ('REQUESTED','APPROVED','REJECTED','EXPIRED','USED','CANCELLED')),
  constraint bp_price_authorizations_operation check (btrim(operation_type)<>'' and btrim(operation_ref)<>''),
  constraint bp_price_authorizations_expiry check (expires_at is null or expires_at>=requested_at),
  constraint bp_price_authorizations_decision_shape check (status not in ('APPROVED','REJECTED') or (decided_at is not null and decided_by is not null)),
  constraint bp_price_authorizations_used_shape check (status<>'USED' or used_at is not null),
  constraint bp_price_authorizations_idempotency_uq unique(business_unit_id,idempotency_key),
  constraint bp_price_authorizations_operation_uq unique(operation_type,operation_ref,product_assignment_id,price_level_id)
);

create table bp.model_cycles (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references inventory.products(id),
  product_assignment_id uuid references bp.product_assignments(id),
  profile_version_id uuid references bp.profile_versions(id),
  period_start date not null,
  period_end date not null,
  initial_stock numeric(20,4) not null default 0,
  purchased_units numeric(20,4) not null default 0,
  available_units numeric(20,4) not null default 0,
  units_sold numeric(20,4) not null default 0,
  final_stock numeric(20,4) not null default 0,
  average_cost numeric(20,4) not null default 0,
  revenue numeric(20,4) not null default 0,
  profit numeric(20,4) not null default 0,
  average_price numeric(20,4) not null default 0,
  average_price_level numeric(8,4),
  rotation_rate numeric(12,8),
  conversion_rate numeric(12,8),
  inventory_days numeric(12,4),
  performance_score numeric(8,4),
  confidence_pct numeric(8,4),
  status text not null default 'DRAFT',
  created_at timestamptz not null default now(),
  created_by uuid references iam.users(id),
  updated_at timestamptz not null default now(),
  updated_by uuid references iam.users(id),
  constraint bp_model_cycles_dates check (period_end>=period_start),
  constraint bp_model_cycles_nonnegative check (initial_stock>=0 and purchased_units>=0 and available_units>=0 and units_sold>=0 and final_stock>=0 and average_cost>=0 and revenue>=0 and average_price>=0),
  constraint bp_model_cycles_rates check ((rotation_rate is null or rotation_rate>=0) and (conversion_rate is null or conversion_rate between 0 and 1)),
  constraint bp_model_cycles_scores check ((performance_score is null or performance_score between 0 and 100) and (confidence_pct is null or confidence_pct between 0 and 100)),
  constraint bp_model_cycles_status check (status in ('DRAFT','RUNNING','PUBLISHED','CANCELLED')),
  constraint bp_model_cycles_product_period_uq unique(product_id,period_start,period_end)
);

create table bp.recommendations (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references inventory.products(id),
  current_assignment_id uuid references bp.product_assignments(id),
  current_profile_version_id uuid references bp.profile_versions(id),
  recommended_profile_id uuid references bp.profiles(id),
  recommendation_type text not null,
  confidence_pct numeric(8,4),
  reason text not null,
  source_cycle_id uuid references bp.model_cycles(id),
  status text not null default 'NEW',
  created_at timestamptz not null default now(),
  created_by uuid references iam.users(id),
  approved_by uuid references iam.users(id),
  approved_at timestamptz,
  rejected_by uuid references iam.users(id),
  rejected_at timestamptz,
  decision_reason text,
  constraint bp_recommendations_confidence check (confidence_pct is null or confidence_pct between 0 and 100),
  constraint bp_recommendations_reason check (btrim(reason)<>''),
  constraint bp_recommendations_status check (status in ('NEW','APPROVED','REJECTED','EXPIRED','APPLIED')),
  constraint bp_recommendations_decision_shape check (
    (status<>'APPROVED' or (approved_by is not null and approved_at is not null)) and
    (status<>'REJECTED' or (rejected_by is not null and rejected_at is not null))
  )
);

create table bp.cost_simulations (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references inventory.products(id),
  current_cost numeric(20,4) not null,
  proposed_cost numeric(20,4) not null,
  current_assignment_id uuid references bp.product_assignments(id),
  current_profile_version_id uuid references bp.profile_versions(id),
  recommended_profile_id uuid references bp.profiles(id),
  historical_effective_price numeric(20,4),
  viable_cost numeric(20,4),
  risk_level text,
  result_json jsonb not null default '{}'::jsonb,
  status text not null default 'PUBLISHED',
  created_by uuid references iam.users(id),
  created_at timestamptz not null default now(),
  constraint bp_cost_simulations_costs check (current_cost>=0 and proposed_cost>=0 and (historical_effective_price is null or historical_effective_price>=0) and (viable_cost is null or viable_cost>=0)),
  constraint bp_cost_simulations_risk check (risk_level is null or risk_level in ('LOW','MEDIUM','HIGH','CRITICAL')),
  constraint bp_cost_simulations_status check (status in ('DRAFT','PUBLISHED','CANCELLED'))
);

create table bp.sales_tracking (
  id uuid primary key default gen_random_uuid(),
  source_sale_ref text not null,
  source_quote_ref text,
  product_id uuid not null references inventory.products(id),
  product_name_snapshot text not null,
  category_id uuid references inventory.product_categories(id),
  product_assignment_id uuid references bp.product_assignments(id),
  profile_version_id uuid references bp.profile_versions(id),
  price_level_id uuid references bp.price_levels(id),
  cost_snapshot numeric(20,4) not null,
  raw_price_snapshot numeric(20,4) not null,
  final_price numeric(20,4) not null,
  sale_price numeric(20,4) not null,
  profit_amount numeric(20,4) not null,
  seller_ref text,
  customer_ref text,
  transaction_type text,
  commercial_modality text,
  source text,
  campaign text,
  channel text,
  sale_date timestamptz not null,
  created_at timestamptz not null default now(),
  constraint bp_sales_tracking_prices check (cost_snapshot>=0 and raw_price_snapshot>=0 and final_price>=0 and sale_price>=0),
  constraint bp_sales_tracking_sale_product_uq unique(source_sale_ref,product_id,product_assignment_id)
);

create table bp.supplier_analysis (
  id uuid primary key default gen_random_uuid(),
  supplier_id uuid not null references procurement.suppliers(id),
  product_id uuid not null references inventory.products(id),
  historical_cost numeric(20,4),
  current_cost numeric(20,4),
  proposed_cost numeric(20,4),
  viable_cost numeric(20,4),
  units_purchased numeric(20,4) not null default 0,
  units_sold numeric(20,4) not null default 0,
  revenue numeric(20,4) not null default 0,
  profit numeric(20,4) not null default 0,
  rotation_rate numeric(12,8),
  risk_level text,
  recommendation text,
  period_start date not null,
  period_end date not null,
  status text not null default 'PUBLISHED',
  created_at timestamptz not null default now(),
  created_by uuid references iam.users(id),
  constraint bp_supplier_analysis_costs check (coalesce(historical_cost,0)>=0 and coalesce(current_cost,0)>=0 and coalesce(proposed_cost,0)>=0 and coalesce(viable_cost,0)>=0),
  constraint bp_supplier_analysis_units check (units_purchased>=0 and units_sold>=0 and revenue>=0),
  constraint bp_supplier_analysis_dates check (period_end>=period_start),
  constraint bp_supplier_analysis_risk check (risk_level is null or risk_level in ('LOW','MEDIUM','HIGH','CRITICAL')),
  constraint bp_supplier_analysis_status check (status in ('DRAFT','PUBLISHED','CANCELLED')),
  constraint bp_supplier_analysis_supplier_product_period_uq unique(supplier_id,product_id,period_start,period_end)
);

create index bp_profiles_bu_status_idx on bp.profiles(business_unit_id,status);
create index bp_profile_versions_profile_status_idx on bp.profile_versions(profile_id,status,valid_from desc);
create index bp_product_assignments_profile_idx on bp.product_assignments(profile_id,profile_version_id);
create index bp_product_assignments_product_status_idx on bp.product_assignments(product_id,status);
create index bp_price_levels_profile_version_idx on bp.price_levels(profile_version_id);
create index bp_price_authorizations_bu_status_idx on bp.price_authorizations(business_unit_id,status,expires_at);
create index bp_price_authorizations_operation_idx on bp.price_authorizations(operation_type,operation_ref);
create index bp_model_cycles_product_period_idx on bp.model_cycles(product_id,period_start,period_end);
create index bp_recommendations_product_status_idx on bp.recommendations(product_id,status,created_at desc);
create index bp_cost_simulations_product_created_idx on bp.cost_simulations(product_id,created_at desc);
create index bp_sales_tracking_product_sale_idx on bp.sales_tracking(product_id,sale_date desc);
create index bp_supplier_analysis_product_period_idx on bp.supplier_analysis(product_id,period_start,period_end);

-- Legacy bp.price_exceptions is intentionally not created: pricing below the BP floor is not an active capability.
