-- CYPMBX FASE 4 — Sales Quotations core

create schema if not exists sales;
revoke all on schema sales from public,anon,authenticated;
grant usage on schema sales to app_api,app_worker;

create table sales.quotations (
  id uuid primary key default gen_random_uuid(),
  business_unit_id uuid not null references platform.business_units(id),
  party_id uuid not null references customer.parties(id),
  customer_profile_id uuid references customer.customer_profiles(id),
  opportunity_id uuid,
  seller_profile_id uuid not null references commercial.seller_profiles(id),
  quotation_number text not null,
  status text not null default 'ACTIVE',
  current_version_id uuid,
  created_at timestamptz not null default now(),
  created_by uuid references iam.users(id),
  updated_at timestamptz not null default now(),
  updated_by uuid references iam.users(id),
  cancelled_at timestamptz,
  cancelled_by uuid references iam.users(id),
  cancel_reason text,
  version_no integer not null default 1,
  constraint sales_quotations_number_nonempty check (btrim(quotation_number)<>''),
  constraint sales_quotations_status check (status in ('ACTIVE','CANCELLED','CONVERTED')),
  constraint sales_quotations_version_positive check (version_no>0),
  constraint sales_quotations_cancel_shape check (
    (status='CANCELLED' and cancelled_at is not null and cancelled_by is not null and nullif(btrim(cancel_reason),'') is not null)
    or status<>'CANCELLED'
  ),
  constraint sales_quotations_bu_number_uq unique(business_unit_id,quotation_number)
);
comment on column sales.quotations.opportunity_id is 'Contract reference to future CRM opportunity SoR; FK added when CRM schema is implemented.';

create table sales.quotation_versions (
  id uuid primary key default gen_random_uuid(),
  quotation_id uuid not null references sales.quotations(id) on delete restrict,
  version_no integer not null,
  status text not null default 'DRAFT',
  currency_code text not null references platform.currencies(code),
  commercial_mode text not null,
  subtotal numeric(20,4) not null default 0,
  discount_amount numeric(20,4) not null default 0,
  tax_amount numeric(20,4) not null default 0,
  total numeric(20,4) not null default 0,
  terms_snapshot jsonb not null default '{}'::jsonb,
  fiscal_request_snapshot jsonb,
  layaway_terms_snapshot jsonb,
  external_financing_snapshot jsonb,
  logistics_quote_ref text,
  issued_at timestamptz,
  issued_by uuid references iam.users(id),
  supersedes_version_id uuid references sales.quotation_versions(id),
  created_at timestamptz not null default now(),
  created_by uuid references iam.users(id),
  constraint sales_quotation_versions_version_positive check (version_no>0),
  constraint sales_quotation_versions_status check (status in ('DRAFT','ISSUED','SUPERSEDED','CANCELLED')),
  constraint sales_quotation_versions_mode check (commercial_mode in ('CASH','LAYAWAY','EXTERNAL_FINANCING','CP_CREDIT','COD')),
  constraint sales_quotation_versions_amounts check (subtotal>=0 and discount_amount>=0 and tax_amount>=0 and total>=0),
  constraint sales_quotation_versions_issued_shape check (status not in ('ISSUED','SUPERSEDED') or (issued_at is not null and issued_by is not null)),
  constraint sales_quotation_versions_no_self_supersede check (supersedes_version_id is null or supersedes_version_id<>id),
  constraint sales_quotation_versions_quote_version_uq unique(quotation_id,version_no)
);

alter table sales.quotations
  add constraint sales_quotations_current_version_fkey
  foreign key(current_version_id) references sales.quotation_versions(id) on delete restrict;

create table sales.quotation_version_lines (
  id uuid primary key default gen_random_uuid(),
  quotation_version_id uuid not null references sales.quotation_versions(id) on delete restrict,
  line_no integer not null,
  line_type text not null,
  product_id uuid references inventory.products(id),
  description_snapshot text not null,
  quantity numeric(20,4) not null,
  warehouse_id uuid references inventory.warehouses(id),
  cost_version_id uuid references inventory.cost_versions(id),
  cost_snapshot numeric(20,4) not null default 0,
  bp_assignment_id uuid references bp.product_assignments(id),
  bp_profile_version_id uuid references bp.profile_versions(id),
  price_level_id uuid references bp.price_levels(id),
  bp_authorization_id uuid references bp.price_authorizations(id),
  mathematical_price_snapshot numeric(20,4),
  unit_price numeric(20,4) not null,
  discount_amount numeric(20,4) not null default 0,
  tax_rate_snapshot numeric(12,8) not null default 0,
  tax_amount numeric(20,4) not null default 0,
  subtotal numeric(20,4) not null,
  total numeric(20,4) not null,
  service_code text,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  created_by uuid references iam.users(id),
  constraint sales_quote_lines_line_no_positive check (line_no>0),
  constraint sales_quote_lines_type check (line_type in ('PRODUCT','SERVICE')),
  constraint sales_quote_lines_shape check (
    (line_type='PRODUCT' and product_id is not null)
    or (line_type='SERVICE' and (product_id is not null or nullif(btrim(service_code),'') is not null))
  ),
  constraint sales_quote_lines_description_nonempty check (btrim(description_snapshot)<>''),
  constraint sales_quote_lines_quantity_positive check (quantity>0),
  constraint sales_quote_lines_amounts check (
    cost_snapshot>=0 and coalesce(mathematical_price_snapshot,0)>=0 and unit_price>=0 and discount_amount>=0
    and tax_rate_snapshot>=0 and tax_amount>=0 and subtotal>=0 and total>=0
  ),
  constraint sales_quote_lines_version_line_uq unique(quotation_version_id,line_no)
);

create index sales_quotations_party_status_idx on sales.quotations(party_id,status);
create index sales_quotations_seller_status_idx on sales.quotations(seller_profile_id,status);
create index sales_quotations_opportunity_idx on sales.quotations(opportunity_id) where opportunity_id is not null;
create index sales_quotation_versions_quote_status_idx on sales.quotation_versions(quotation_id,status,version_no desc);
create index sales_quotation_versions_supersedes_idx on sales.quotation_versions(supersedes_version_id) where supersedes_version_id is not null;
create index sales_quote_lines_product_idx on sales.quotation_version_lines(product_id) where product_id is not null;
create index sales_quote_lines_warehouse_idx on sales.quotation_version_lines(warehouse_id) where warehouse_id is not null;
create index sales_quote_lines_bp_idx on sales.quotation_version_lines(bp_assignment_id,price_level_id) where bp_assignment_id is not null;
create index sales_quote_lines_authorization_idx on sales.quotation_version_lines(bp_authorization_id) where bp_authorization_id is not null;
