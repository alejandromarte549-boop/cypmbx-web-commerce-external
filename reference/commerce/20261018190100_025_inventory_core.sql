-- CYPMBX FASE 4 — Inventory canonical physical model

create schema if not exists inventory;
revoke all on schema inventory from public, anon, authenticated;
grant usage on schema inventory to app_api, app_worker, app_readonly;
grant usage, create on schema inventory to app_migrator;

create table inventory.product_categories (
  id uuid primary key default gen_random_uuid(),
  business_unit_id uuid not null references platform.business_units(id) on delete restrict,
  parent_category_id uuid references inventory.product_categories(id) on delete restrict,
  code text not null,
  name text not null,
  description text,
  status text not null default 'ACTIVE',
  sort_order int not null default 100,
  created_at timestamptz not null default now(), created_by uuid references iam.users(id) on delete restrict,
  updated_at timestamptz, updated_by uuid references iam.users(id) on delete restrict,
  version_no bigint not null default 1,
  constraint product_categories_code_nonempty check (btrim(code)<>''),
  constraint product_categories_name_nonempty check (btrim(name)<>''),
  constraint product_categories_not_self check (parent_category_id is null or parent_category_id<>id),
  constraint product_categories_status check (status in ('ACTIVE','INACTIVE')),
  constraint product_categories_sort_order check (sort_order>=0),
  unique(business_unit_id,code)
);
create index inventory_product_categories_parent_idx on inventory.product_categories(parent_category_id);
create index inventory_product_categories_bu_status_idx on inventory.product_categories(business_unit_id,status);

create table inventory.units_of_measure (
  id uuid primary key default gen_random_uuid(),
  code text not null,
  name text not null,
  symbol text,
  decimal_allowed boolean not null default false,
  precision_scale smallint not null default 0,
  status text not null default 'ACTIVE',
  created_at timestamptz not null default now(), created_by uuid references iam.users(id) on delete restrict,
  updated_at timestamptz, updated_by uuid references iam.users(id) on delete restrict,
  version_no bigint not null default 1,
  constraint units_code_nonempty check (btrim(code)<>''),
  constraint units_name_nonempty check (btrim(name)<>''),
  constraint units_precision check (precision_scale between 0 and 6),
  constraint units_status check (status in ('ACTIVE','INACTIVE')),
  unique(code)
);

create table inventory.products (
  id uuid primary key default gen_random_uuid(),
  business_unit_id uuid not null references platform.business_units(id) on delete restrict,
  category_id uuid references inventory.product_categories(id) on delete restrict,
  uom_id uuid not null references inventory.units_of_measure(id) on delete restrict,
  sku text not null,
  name text not null,
  description text,
  product_type text not null,
  serialized boolean not null default false,
  lot_tracked boolean not null default false,
  tax_category_code text,
  status text not null default 'ACTIVE',
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(), created_by uuid references iam.users(id) on delete restrict,
  updated_at timestamptz, updated_by uuid references iam.users(id) on delete restrict,
  version_no bigint not null default 1,
  constraint products_sku_nonempty check (btrim(sku)<>''),
  constraint products_name_nonempty check (btrim(name)<>''),
  constraint products_type check (product_type in ('STOCK','SERVICE','NON_STOCK')),
  constraint products_service_shape check (product_type<>'SERVICE' or (not serialized and not lot_tracked)),
  constraint products_status check (status in ('ACTIVE','INACTIVE','ARCHIVED')),
  unique(business_unit_id,sku)
);
create index inventory_products_category_status_idx on inventory.products(category_id,status);
create index inventory_products_name_idx on inventory.products(lower(name));
create index inventory_products_bu_type_status_idx on inventory.products(business_unit_id,product_type,status);

create table inventory.warehouses (
  id uuid primary key default gen_random_uuid(),
  legal_entity_id uuid not null references platform.legal_entities(id) on delete restrict,
  business_unit_id uuid not null references platform.business_units(id) on delete restrict,
  location_id uuid references platform.locations(id) on delete restrict,
  code text not null,
  name text not null,
  warehouse_type text not null default 'STANDARD',
  status text not null default 'ACTIVE',
  allows_sales boolean not null default true,
  allows_receipts boolean not null default true,
  created_at timestamptz not null default now(), created_by uuid references iam.users(id) on delete restrict,
  updated_at timestamptz, updated_by uuid references iam.users(id) on delete restrict,
  version_no bigint not null default 1,
  constraint warehouses_code_nonempty check (btrim(code)<>''),
  constraint warehouses_name_nonempty check (btrim(name)<>''),
  constraint warehouses_type check (warehouse_type in ('STANDARD','TRANSIT','QUARANTINE','RETURNS')),
  constraint warehouses_status check (status in ('ACTIVE','INACTIVE','ARCHIVED')),
  unique(business_unit_id,code)
);
create index inventory_warehouses_location_idx on inventory.warehouses(location_id);
create index inventory_warehouses_bu_status_idx on inventory.warehouses(business_unit_id,status);

create table inventory.cost_versions (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references inventory.products(id) on delete restrict,
  cost_type text not null,
  amount numeric(20,4) not null,
  currency_code char(3) not null references platform.currencies(code) on delete restrict,
  effective_at timestamptz not null,
  source_domain text not null,
  source_entity_type text not null,
  source_entity_id uuid,
  created_at timestamptz not null default now(),
  created_by uuid references iam.users(id) on delete restrict,
  constraint cost_versions_amount check (amount>=0),
  constraint cost_versions_type check (cost_type in ('ACTUAL','LANDED','STANDARD','REFERENCE')),
  unique(product_id,cost_type,effective_at)
);
create index inventory_cost_versions_product_effective_idx on inventory.cost_versions(product_id,effective_at desc);

create table inventory.lots (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references inventory.products(id) on delete restrict,
  lot_code text not null,
  manufactured_on date,
  expires_on date,
  status text not null default 'ACTIVE',
  created_at timestamptz not null default now(), created_by uuid references iam.users(id) on delete restrict,
  updated_at timestamptz, updated_by uuid references iam.users(id) on delete restrict,
  version_no bigint not null default 1,
  constraint lots_code_nonempty check (btrim(lot_code)<>''),
  constraint lots_dates check (expires_on is null or manufactured_on is null or expires_on>=manufactured_on),
  constraint lots_status check (status in ('ACTIVE','EXHAUSTED','BLOCKED','EXPIRED')),
  unique(product_id,lot_code)
);
create index inventory_lots_product_status_expiry_idx on inventory.lots(product_id,status,expires_on);

create table inventory.stock_movements (
  id uuid primary key default gen_random_uuid(),
  legal_entity_id uuid not null references platform.legal_entities(id) on delete restrict,
  business_unit_id uuid not null references platform.business_units(id) on delete restrict,
  movement_type text not null,
  status text not null default 'POSTED',
  movement_number text not null,
  occurred_at timestamptz not null default now(),
  source_domain text not null,
  source_entity_type text not null,
  source_entity_id uuid,
  reverses_movement_id uuid references inventory.stock_movements(id) on delete restrict,
  reason text,
  idempotency_key text not null,
  created_at timestamptz not null default now(),
  created_by uuid references iam.users(id) on delete restrict,
  constraint stock_movements_status check (status in ('POSTED','REVERSED')),
  constraint stock_movements_type check (movement_type in ('INITIAL','RECEIPT_IN','SALE_OUT','TRANSFER_OUT','TRANSFER_IN','ADJUSTMENT_POSITIVE','ADJUSTMENT_NEGATIVE','CUSTOMER_RETURN','SUPPLIER_RETURN','WRITE_OFF','REVERSAL')),
  constraint stock_movements_reversal_shape check ((movement_type='REVERSAL' and reverses_movement_id is not null) or (movement_type<>'REVERSAL' and reverses_movement_id is null)),
  constraint stock_movements_not_self_reversal check (reverses_movement_id is null or reverses_movement_id<>id),
  constraint stock_movements_number_nonempty check (btrim(movement_number)<>''),
  constraint stock_movements_idempotency_nonempty check (btrim(idempotency_key)<>''),
  unique(business_unit_id,idempotency_key),
  unique(business_unit_id,movement_number)
);
create index inventory_stock_movements_occurred_idx on inventory.stock_movements(business_unit_id,occurred_at desc);
create index inventory_stock_movements_source_idx on inventory.stock_movements(source_domain,source_entity_type,source_entity_id);
create index inventory_stock_movements_reversal_idx on inventory.stock_movements(reverses_movement_id);

create table inventory.stock_balances (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references inventory.products(id) on delete restrict,
  warehouse_id uuid not null references inventory.warehouses(id) on delete restrict,
  on_hand_qty numeric(20,6) not null default 0,
  reserved_qty numeric(20,6) not null default 0,
  in_transit_qty numeric(20,6) not null default 0,
  last_movement_id uuid references inventory.stock_movements(id) on delete restrict,
  updated_at timestamptz not null default now(),
  version_no bigint not null default 1,
  constraint stock_balances_nonnegative check (on_hand_qty>=0 and reserved_qty>=0 and in_transit_qty>=0),
  constraint stock_balances_reserved check (reserved_qty<=on_hand_qty),
  unique(product_id,warehouse_id)
);
create index inventory_stock_balances_warehouse_product_idx on inventory.stock_balances(warehouse_id,product_id);
create index inventory_stock_balances_product_idx on inventory.stock_balances(product_id);
create index inventory_stock_balances_available_idx on inventory.stock_balances(warehouse_id,product_id) where on_hand_qty>reserved_qty;

create table inventory.serials (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references inventory.products(id) on delete restrict,
  serial_number text not null,
  lot_id uuid references inventory.lots(id) on delete restrict,
  current_warehouse_id uuid references inventory.warehouses(id) on delete restrict,
  status text not null default 'AVAILABLE',
  origin_supplier_id uuid,
  origin_receipt_line_id uuid,
  origin_unit_cost numeric(20,4),
  currency_code char(3) references platform.currencies(code) on delete restrict,
  created_at timestamptz not null default now(), created_by uuid references iam.users(id) on delete restrict,
  updated_at timestamptz, updated_by uuid references iam.users(id) on delete restrict,
  version_no bigint not null default 1,
  constraint serials_number_nonempty check (btrim(serial_number)<>''),
  constraint serials_cost_pair check ((origin_unit_cost is null and currency_code is null) or (origin_unit_cost is not null and currency_code is not null)),
  constraint serials_cost_nonnegative check (origin_unit_cost is null or origin_unit_cost>=0),
  constraint serials_status check (status in ('AVAILABLE','RESERVED','IN_TRANSIT','SOLD','RETURNED','DAMAGED','SCRAPPED')),
  unique(product_id,serial_number)
);
create index inventory_serials_warehouse_status_idx on inventory.serials(current_warehouse_id,status);
create index inventory_serials_product_status_idx on inventory.serials(product_id,status);

create table inventory.stock_movement_lines (
  id uuid primary key default gen_random_uuid(),
  movement_id uuid not null references inventory.stock_movements(id) on delete restrict,
  line_no int not null,
  product_id uuid not null references inventory.products(id) on delete restrict,
  warehouse_id uuid not null references inventory.warehouses(id) on delete restrict,
  lot_id uuid references inventory.lots(id) on delete restrict,
  serial_id uuid references inventory.serials(id) on delete restrict,
  quantity_delta numeric(20,6) not null,
  unit_cost_snapshot numeric(20,4),
  currency_code char(3) references platform.currencies(code) on delete restrict,
  metadata jsonb not null default '{}'::jsonb,
  constraint movement_lines_line_positive check (line_no>0),
  constraint movement_lines_quantity_nonzero check (quantity_delta<>0),
  constraint movement_lines_cost_nonnegative check (unit_cost_snapshot is null or unit_cost_snapshot>=0),
  constraint movement_lines_cost_pair check ((unit_cost_snapshot is null and currency_code is null) or (unit_cost_snapshot is not null and currency_code is not null)),
  unique(movement_id,line_no)
);
create index inventory_movement_lines_product_warehouse_idx on inventory.stock_movement_lines(product_id,warehouse_id);
create index inventory_movement_lines_serial_idx on inventory.stock_movement_lines(serial_id);
create index inventory_movement_lines_lot_idx on inventory.stock_movement_lines(lot_id);

create table inventory.serial_history (
  id uuid primary key default gen_random_uuid(),
  serial_id uuid not null references inventory.serials(id) on delete restrict,
  from_status text,
  to_status text not null,
  from_warehouse_id uuid references inventory.warehouses(id) on delete restrict,
  to_warehouse_id uuid references inventory.warehouses(id) on delete restrict,
  movement_id uuid references inventory.stock_movements(id) on delete restrict,
  source_domain text not null,
  source_entity_type text not null,
  source_entity_id uuid,
  occurred_at timestamptz not null default now(),
  actor_user_id uuid references iam.users(id) on delete restrict,
  metadata jsonb not null default '{}'::jsonb,
  constraint serial_history_from_status check (from_status is null or from_status in ('AVAILABLE','RESERVED','IN_TRANSIT','SOLD','RETURNED','DAMAGED','SCRAPPED')),
  constraint serial_history_to_status check (to_status in ('AVAILABLE','RESERVED','IN_TRANSIT','SOLD','RETURNED','DAMAGED','SCRAPPED'))
);
create index inventory_serial_history_serial_time_idx on inventory.serial_history(serial_id,occurred_at desc);
create index inventory_serial_history_movement_idx on inventory.serial_history(movement_id);

create table inventory.reservations (
  id uuid primary key default gen_random_uuid(),
  business_unit_id uuid not null references platform.business_units(id) on delete restrict,
  party_id uuid references customer.parties(id) on delete restrict,
  reservation_type text not null,
  status text not null default 'ACTIVE',
  source_domain text not null,
  source_entity_type text not null,
  source_entity_id uuid not null,
  expires_at timestamptz,
  created_at timestamptz not null default now(), created_by uuid references iam.users(id) on delete restrict,
  updated_at timestamptz, updated_by uuid references iam.users(id) on delete restrict,
  released_at timestamptz, released_by uuid references iam.users(id) on delete restrict,
  consumed_at timestamptz,
  reason text,
  idempotency_key text not null,
  version_no bigint not null default 1,
  constraint reservations_type check (reservation_type in ('TEMPORARY_SALE','LAYAWAY','MANUAL_APPROVED')),
  constraint reservations_status check (status in ('ACTIVE','CONSUMED','RELEASED','EXPIRED','CANCELLED')),
  constraint reservations_temporary_expiry check (reservation_type<>'TEMPORARY_SALE' or status<>'ACTIVE' or (expires_at is not null and expires_at>created_at)),
  constraint reservations_idempotency_nonempty check (btrim(idempotency_key)<>''),
  unique(business_unit_id,idempotency_key)
);
create index inventory_reservations_status_expiry_idx on inventory.reservations(status,expires_at) where status='ACTIVE';
create index inventory_reservations_source_idx on inventory.reservations(source_domain,source_entity_type,source_entity_id);
create index inventory_reservations_party_status_idx on inventory.reservations(party_id,status);

create table inventory.reservation_lines (
  id uuid primary key default gen_random_uuid(),
  reservation_id uuid not null references inventory.reservations(id) on delete restrict,
  line_no int not null,
  product_id uuid not null references inventory.products(id) on delete restrict,
  warehouse_id uuid not null references inventory.warehouses(id) on delete restrict,
  lot_id uuid references inventory.lots(id) on delete restrict,
  serial_id uuid references inventory.serials(id) on delete restrict,
  quantity numeric(20,6) not null,
  consumed_qty numeric(20,6) not null default 0,
  constraint reservation_lines_line_positive check (line_no>0),
  constraint reservation_lines_quantity_positive check (quantity>0),
  constraint reservation_lines_consumed check (consumed_qty>=0 and consumed_qty<=quantity),
  unique(reservation_id,line_no)
);
create index inventory_reservation_lines_warehouse_product_idx on inventory.reservation_lines(warehouse_id,product_id);
create index inventory_reservation_lines_reservation_idx on inventory.reservation_lines(reservation_id);
create index inventory_reservation_lines_serial_idx on inventory.reservation_lines(serial_id) where serial_id is not null;

create table inventory.transfer_orders (
  id uuid primary key default gen_random_uuid(),
  business_unit_id uuid not null references platform.business_units(id) on delete restrict,
  transfer_number text not null,
  source_warehouse_id uuid not null references inventory.warehouses(id) on delete restrict,
  destination_warehouse_id uuid not null references inventory.warehouses(id) on delete restrict,
  status text not null default 'DRAFT',
  requested_at timestamptz, requested_by uuid references iam.users(id) on delete restrict,
  approved_at timestamptz, approved_by uuid references iam.users(id) on delete restrict,
  dispatched_at timestamptz,
  received_at timestamptz,
  idempotency_key text not null,
  created_at timestamptz not null default now(), created_by uuid references iam.users(id) on delete restrict,
  updated_at timestamptz, updated_by uuid references iam.users(id) on delete restrict,
  version_no bigint not null default 1,
  constraint transfer_orders_distinct_warehouses check (source_warehouse_id<>destination_warehouse_id),
  constraint transfer_orders_status check (status in ('DRAFT','REQUESTED','APPROVED','IN_TRANSIT','RECEIVED','CANCELLED')),
  unique(business_unit_id,transfer_number),
  unique(business_unit_id,idempotency_key)
);
create index inventory_transfer_orders_source_status_idx on inventory.transfer_orders(source_warehouse_id,status);
create index inventory_transfer_orders_destination_status_idx on inventory.transfer_orders(destination_warehouse_id,status);

create table inventory.transfer_order_lines (
  id uuid primary key default gen_random_uuid(),
  transfer_order_id uuid not null references inventory.transfer_orders(id) on delete restrict,
  line_no int not null,
  product_id uuid not null references inventory.products(id) on delete restrict,
  lot_id uuid references inventory.lots(id) on delete restrict,
  requested_qty numeric(20,6) not null,
  dispatched_qty numeric(20,6) not null default 0,
  received_qty numeric(20,6) not null default 0,
  constraint transfer_lines_line_positive check (line_no>0),
  constraint transfer_lines_quantities check (requested_qty>0 and received_qty>=0 and dispatched_qty>=0 and received_qty<=dispatched_qty and dispatched_qty<=requested_qty),
  unique(transfer_order_id,line_no)
);
create index inventory_transfer_lines_product_idx on inventory.transfer_order_lines(product_id);

create table inventory.stock_counts (
  id uuid primary key default gen_random_uuid(),
  warehouse_id uuid not null references inventory.warehouses(id) on delete restrict,
  count_number text not null,
  status text not null default 'DRAFT',
  snapshot_at timestamptz not null default now(),
  created_at timestamptz not null default now(), created_by uuid not null references iam.users(id) on delete restrict,
  started_at timestamptz,
  review_at timestamptz,
  posted_at timestamptz, posted_by uuid references iam.users(id) on delete restrict,
  adjustment_movement_id uuid references inventory.stock_movements(id) on delete restrict,
  notes text,
  version_no bigint not null default 1,
  constraint stock_counts_status check (status in ('DRAFT','IN_PROGRESS','REVIEW','POSTED','CANCELLED')),
  constraint stock_counts_posted_shape check (status<>'POSTED' or (posted_at is not null and posted_by is not null and adjustment_movement_id is not null)),
  unique(warehouse_id,count_number)
);
create index inventory_stock_counts_warehouse_status_idx on inventory.stock_counts(warehouse_id,status);

create table inventory.stock_count_lines (
  id uuid primary key default gen_random_uuid(),
  stock_count_id uuid not null references inventory.stock_counts(id) on delete restrict,
  line_no int not null,
  product_id uuid not null references inventory.products(id) on delete restrict,
  lot_id uuid references inventory.lots(id) on delete restrict,
  serial_id uuid references inventory.serials(id) on delete restrict,
  expected_qty numeric(20,6) not null,
  counted_qty numeric(20,6),
  variance_qty numeric(20,6) generated always as (case when counted_qty is null then null else counted_qty-expected_qty end) stored,
  reason text,
  constraint stock_count_lines_line_positive check (line_no>0),
  constraint stock_count_lines_expected check (expected_qty>=0),
  constraint stock_count_lines_counted check (counted_qty is null or counted_qty>=0),
  unique(stock_count_id,line_no)
);
create index inventory_stock_count_lines_product_idx on inventory.stock_count_lines(product_id);
