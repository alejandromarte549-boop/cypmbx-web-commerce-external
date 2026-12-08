-- CYPMBX FASE 4 — Sales Orders core

create table sales.sales_orders (
  id uuid primary key default gen_random_uuid(),
  business_unit_id uuid not null references platform.business_units(id),
  legal_entity_id uuid not null references platform.legal_entities(id),
  party_id uuid not null references customer.parties(id),
  customer_profile_id uuid references customer.customer_profiles(id),
  accepted_quotation_version_id uuid references sales.quotation_versions(id),
  seller_profile_id uuid not null references commercial.seller_profiles(id),
  order_number text not null,
  commercial_mode text not null,
  status text not null default 'DRAFT',
  currency_code text not null references platform.currencies(code),
  subtotal numeric(20,4) not null,
  discount_amount numeric(20,4) not null default 0,
  tax_amount numeric(20,4) not null default 0,
  total numeric(20,4) not null,
  inventory_reservation_id uuid references inventory.reservations(id),
  reservation_expires_at timestamptz,
  credit_application_ref text,
  external_financing_request_id uuid,
  layaway_contract_id uuid,
  idempotency_key text not null,
  created_at timestamptz not null default now(),
  created_by uuid references iam.users(id),
  updated_at timestamptz not null default now(),
  updated_by uuid references iam.users(id),
  processed_at timestamptz,
  processed_by uuid references iam.users(id),
  cancelled_at timestamptz,
  cancelled_by uuid references iam.users(id),
  cancel_reason text,
  version_no integer not null default 1,
  constraint sales_orders_number_nonempty check (btrim(order_number)<>''),
  constraint sales_orders_mode check (commercial_mode in ('CASH','LAYAWAY','EXTERNAL_FINANCING','CP_CREDIT','COD')),
  constraint sales_orders_status check (status in ('DRAFT','RESERVED','CONFIRMED','FULFILLING','COMPLETED','EXPIRED','CANCELLED')),
  constraint sales_orders_amounts check (subtotal>=0 and discount_amount>=0 and tax_amount>=0 and total>=0),
  constraint sales_orders_version_positive check (version_no>0),
  constraint sales_orders_cancel_shape check (
    (status='CANCELLED' and cancelled_at is not null and cancelled_by is not null and nullif(btrim(cancel_reason),'') is not null)
    or status<>'CANCELLED'
  ),
  constraint sales_orders_bu_number_uq unique(business_unit_id,order_number),
  constraint sales_orders_bu_idempotency_uq unique(business_unit_id,idempotency_key)
);
comment on column sales.sales_orders.credit_application_ref is 'Contract reference to future Credit SoR; no local Credit placeholder table is created.';
comment on column sales.sales_orders.external_financing_request_id is 'Future Sales external-financing request reference; FK added with that subdomain.';
comment on column sales.sales_orders.layaway_contract_id is 'Future Sales layaway contract reference; FK added with that subdomain.';

create table sales.sales_order_lines (
  id uuid primary key default gen_random_uuid(),
  sales_order_id uuid not null references sales.sales_orders(id) on delete restrict,
  line_no integer not null,
  source_quotation_version_line_id uuid references sales.quotation_version_lines(id),
  line_type text not null,
  product_id uuid references inventory.products(id),
  description_snapshot text not null,
  quantity numeric(20,4) not null,
  warehouse_id uuid references inventory.warehouses(id),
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
  reservation_line_id uuid references inventory.reservation_lines(id),
  fulfillment_status text not null default 'PENDING',
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  created_by uuid references iam.users(id),
  constraint sales_order_lines_line_no_positive check (line_no>0),
  constraint sales_order_lines_type check (line_type in ('PRODUCT','SERVICE')),
  constraint sales_order_lines_shape check ((line_type='PRODUCT' and product_id is not null) or line_type='SERVICE'),
  constraint sales_order_lines_description_nonempty check (btrim(description_snapshot)<>''),
  constraint sales_order_lines_quantity_positive check (quantity>0),
  constraint sales_order_lines_amounts check (
    cost_snapshot>=0 and coalesce(mathematical_price_snapshot,0)>=0 and unit_price>=0 and discount_amount>=0
    and tax_rate_snapshot>=0 and tax_amount>=0 and subtotal>=0 and total>=0
  ),
  constraint sales_order_lines_fulfillment_nonempty check (btrim(fulfillment_status)<>''),
  constraint sales_order_lines_order_line_uq unique(sales_order_id,line_no)
);

create index sales_orders_party_status_created_idx on sales.sales_orders(party_id,status,created_at desc);
create index sales_orders_seller_status_created_idx on sales.sales_orders(seller_profile_id,status,created_at desc);
create index sales_orders_bu_status_created_idx on sales.sales_orders(business_unit_id,status,created_at desc);
create index sales_orders_quote_version_idx on sales.sales_orders(accepted_quotation_version_id) where accepted_quotation_version_id is not null;
create index sales_orders_reservation_idx on sales.sales_orders(inventory_reservation_id) where inventory_reservation_id is not null;
create index sales_order_lines_product_idx on sales.sales_order_lines(product_id) where product_id is not null;
create index sales_order_lines_source_quote_line_idx on sales.sales_order_lines(source_quotation_version_line_id) where source_quotation_version_line_id is not null;
create index sales_order_lines_reservation_line_idx on sales.sales_order_lines(reservation_line_id) where reservation_line_id is not null;
