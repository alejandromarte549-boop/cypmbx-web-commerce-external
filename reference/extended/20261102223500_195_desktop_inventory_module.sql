-- CYPMBX D3-01 — Inventory Desktop curated API
-- Browser remains closed to inventory.*; mutations delegate to canonical inventory commands.

create or replace function api.inventory_desktop_warehouses(p_business_unit_id uuid)
returns table(warehouse_id uuid,code text,name text,warehouse_type text,status text,allows_sales boolean,allows_receipts boolean,location_id uuid)
language plpgsql stable security definer set search_path=''
as $$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('INVENTORY.READ',null,p_business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  return query select w.id,w.code,w.name,w.warehouse_type,w.status,w.allows_sales,w.allows_receipts,w.location_id
  from inventory.warehouses w where w.business_unit_id=p_business_unit_id order by w.name;
end $$;

create or replace function api.inventory_desktop_products(p_business_unit_id uuid,p_search text default null,p_limit integer default 200,p_offset integer default 0)
returns table(product_id uuid,sku text,name text,description text,product_type text,serialized boolean,lot_tracked boolean,status text,category_id uuid,category_name text,uom_id uuid,uom_code text,uom_name text)
language plpgsql stable security definer set search_path=''
as $$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('INVENTORY.READ',null,p_business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  return query
  select p.id,p.sku,p.name,p.description,p.product_type,p.serialized,p.lot_tracked,p.status,p.category_id,c.name,p.uom_id,u.code,u.name
  from inventory.products p
  left join inventory.product_categories c on c.id=p.category_id
  join inventory.units_of_measure u on u.id=p.uom_id
  where p.business_unit_id=p_business_unit_id
    and (nullif(btrim(coalesce(p_search,'')),'') is null or p.sku ilike '%'||btrim(p_search)||'%' or p.name ilike '%'||btrim(p_search)||'%')
  order by p.name,p.sku
  limit greatest(1,least(coalesce(p_limit,200),500)) offset greatest(coalesce(p_offset,0),0);
end $$;

create or replace function api.inventory_desktop_stock(p_business_unit_id uuid,p_warehouse_id uuid default null,p_search text default null,p_limit integer default 300,p_offset integer default 0)
returns table(product_id uuid,sku text,product_name text,warehouse_id uuid,warehouse_name text,on_hand_qty numeric,reserved_qty numeric,in_transit_qty numeric,available_qty numeric,updated_at timestamptz)
language plpgsql stable security definer set search_path=''
as $$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('INVENTORY.READ',null,p_business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  return query
  select p.id,p.sku,p.name,w.id,w.name,s.on_hand_qty,s.reserved_qty,s.in_transit_qty,(s.on_hand_qty-s.reserved_qty),s.updated_at
  from inventory.stock_balances s join inventory.products p on p.id=s.product_id join inventory.warehouses w on w.id=s.warehouse_id
  where p.business_unit_id=p_business_unit_id and w.business_unit_id=p_business_unit_id
    and (p_warehouse_id is null or w.id=p_warehouse_id)
    and (nullif(btrim(coalesce(p_search,'')),'') is null or p.sku ilike '%'||btrim(p_search)||'%' or p.name ilike '%'||btrim(p_search)||'%')
  order by p.name,w.name limit greatest(1,least(coalesce(p_limit,300),500)) offset greatest(coalesce(p_offset,0),0);
end $$;

create or replace function api.inventory_desktop_movements(p_business_unit_id uuid,p_limit integer default 100,p_offset integer default 0)
returns table(movement_id uuid,movement_type text,status text,movement_number text,occurred_at timestamptz,source_domain text,source_entity_type text,source_entity_id uuid,reason text,reverses_movement_id uuid)
language plpgsql stable security definer set search_path=''
as $$
begin
 if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
 if not iam.has_permission('INVENTORY.READ',null,p_business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
 return query select m.id,m.movement_type,m.status,m.movement_number,m.occurred_at,m.source_domain,m.source_entity_type,m.source_entity_id,m.reason,m.reverses_movement_id
 from inventory.stock_movements m where m.business_unit_id=p_business_unit_id order by m.occurred_at desc
 limit greatest(1,least(coalesce(p_limit,100),500)) offset greatest(coalesce(p_offset,0),0);
end $$;

create or replace function api.inventory_desktop_reservations(p_business_unit_id uuid,p_limit integer default 100,p_offset integer default 0)
returns table(reservation_id uuid,party_id uuid,reservation_type text,status text,source_domain text,source_entity_type text,source_entity_id uuid,expires_at timestamptz,created_at timestamptz,reason text,version_no bigint)
language plpgsql stable security definer set search_path=''
as $$
begin
 if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
 if not iam.has_permission('INVENTORY.READ',null,p_business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
 return query select r.id,r.party_id,r.reservation_type,r.status,r.source_domain,r.source_entity_type,r.source_entity_id,r.expires_at,r.created_at,r.reason,r.version_no
 from inventory.reservations r where r.business_unit_id=p_business_unit_id order by r.created_at desc
 limit greatest(1,least(coalesce(p_limit,100),500)) offset greatest(coalesce(p_offset,0),0);
end $$;

create or replace function api.inventory_desktop_transfers(p_business_unit_id uuid,p_limit integer default 100,p_offset integer default 0)
returns table(transfer_id uuid,transfer_number text,source_warehouse_id uuid,source_warehouse_name text,destination_warehouse_id uuid,destination_warehouse_name text,status text,requested_at timestamptz,approved_at timestamptz,dispatched_at timestamptz,received_at timestamptz,version_no bigint)
language plpgsql stable security definer set search_path=''
as $$
begin
 if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
 if not iam.has_permission('INVENTORY.READ',null,p_business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
 return query select t.id,t.transfer_number,t.source_warehouse_id,sw.name,t.destination_warehouse_id,dw.name,t.status,t.requested_at,t.approved_at,t.dispatched_at,t.received_at,t.version_no
 from inventory.transfer_orders t join inventory.warehouses sw on sw.id=t.source_warehouse_id join inventory.warehouses dw on dw.id=t.destination_warehouse_id
 where t.business_unit_id=p_business_unit_id order by t.created_at desc
 limit greatest(1,least(coalesce(p_limit,100),500)) offset greatest(coalesce(p_offset,0),0);
end $$;

create or replace function api.inventory_desktop_counts(p_business_unit_id uuid,p_limit integer default 100,p_offset integer default 0)
returns table(stock_count_id uuid,count_number text,warehouse_id uuid,warehouse_name text,status text,snapshot_at timestamptz,started_at timestamptz,review_at timestamptz,posted_at timestamptz,notes text,version_no bigint)
language plpgsql stable security definer set search_path=''
as $$
begin
 if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
 if not iam.has_permission('INVENTORY.READ',null,p_business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
 return query select c.id,c.count_number,c.warehouse_id,w.name,c.status,c.snapshot_at,c.started_at,c.review_at,c.posted_at,c.notes,c.version_no
 from inventory.stock_counts c join inventory.warehouses w on w.id=c.warehouse_id
 where w.business_unit_id=p_business_unit_id order by c.created_at desc
 limit greatest(1,least(coalesce(p_limit,100),500)) offset greatest(coalesce(p_offset,0),0);
end $$;

create or replace function api.inventory_desktop_serials(p_business_unit_id uuid,p_search text default null,p_limit integer default 100,p_offset integer default 0)
returns table(serial_id uuid,serial_number text,product_id uuid,sku text,product_name text,lot_id uuid,lot_code text,current_warehouse_id uuid,warehouse_name text,status text)
language plpgsql stable security definer set search_path=''
as $$
begin
 if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
 if not iam.has_permission('INVENTORY.READ',null,p_business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
 return query select s.id,s.serial_number,p.id,p.sku,p.name,s.lot_id,l.lot_code,s.current_warehouse_id,w.name,s.status
 from inventory.serials s join inventory.products p on p.id=s.product_id left join inventory.lots l on l.id=s.lot_id left join inventory.warehouses w on w.id=s.current_warehouse_id
 where p.business_unit_id=p_business_unit_id and (nullif(btrim(coalesce(p_search,'')),'') is null or s.serial_number ilike '%'||btrim(p_search)||'%' or p.sku ilike '%'||btrim(p_search)||'%' or p.name ilike '%'||btrim(p_search)||'%')
 order by s.created_at desc limit greatest(1,least(coalesce(p_limit,100),500)) offset greatest(coalesce(p_offset,0),0);
end $$;

create or replace function api.inventory_desktop_create_transfer(p_business_unit_id uuid,p_transfer_number text,p_source_warehouse_id uuid,p_destination_warehouse_id uuid,p_idempotency_key text,p_lines jsonb)
returns uuid language plpgsql security definer set search_path=''
as $$ begin
 if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
 if not iam.has_permission('INVENTORY.MOVE',null,p_business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
 return inventory.create_transfer_order(p_business_unit_id,p_transfer_number,p_source_warehouse_id,p_destination_warehouse_id,p_idempotency_key,p_lines);
end $$;

create or replace function api.inventory_desktop_transition_transfer(p_transfer_id uuid,p_action text,p_expected_version_no bigint,p_reason text default null)
returns jsonb language plpgsql security definer set search_path=''
as $$ declare v_bu uuid; begin
 if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
 select business_unit_id into v_bu from inventory.transfer_orders where id=p_transfer_id;
 if v_bu is null or not iam.has_permission('INVENTORY.MOVE',null,v_bu,null) then raise exception 'PERMISSION_DENIED'; end if;
 perform inventory.transition_transfer_order(p_transfer_id,p_action,p_expected_version_no,p_reason);
 return jsonb_build_object('transfer_id',p_transfer_id,'action',p_action);
end $$;

create or replace function api.inventory_desktop_create_count(p_warehouse_id uuid,p_count_number text,p_product_ids uuid[] default null)
returns uuid language plpgsql security definer set search_path=''
as $$ declare v_bu uuid; begin
 if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
 select business_unit_id into v_bu from inventory.warehouses where id=p_warehouse_id;
 if v_bu is null or not iam.has_permission('INVENTORY.MANAGE',null,v_bu,null) then raise exception 'PERMISSION_DENIED'; end if;
 return inventory.create_stock_count(p_warehouse_id,p_count_number,p_product_ids);
end $$;

create or replace function api.inventory_desktop_transition_count(p_stock_count_id uuid,p_action text,p_expected_version_no bigint,p_reason text default null)
returns jsonb language plpgsql security definer set search_path=''
as $$ declare v_bu uuid; begin
 if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
 select w.business_unit_id into v_bu from inventory.stock_counts c join inventory.warehouses w on w.id=c.warehouse_id where c.id=p_stock_count_id;
 if v_bu is null or not iam.has_permission('INVENTORY.MANAGE',null,v_bu,null) then raise exception 'PERMISSION_DENIED'; end if;
 perform inventory.transition_stock_count(p_stock_count_id,p_action,p_expected_version_no,p_reason);
 return jsonb_build_object('stock_count_id',p_stock_count_id,'action',p_action);
end $$;

revoke all on function api.inventory_desktop_warehouses(uuid) from public,anon;
revoke all on function api.inventory_desktop_products(uuid,text,integer,integer) from public,anon;
revoke all on function api.inventory_desktop_stock(uuid,uuid,text,integer,integer) from public,anon;
revoke all on function api.inventory_desktop_movements(uuid,integer,integer) from public,anon;
revoke all on function api.inventory_desktop_reservations(uuid,integer,integer) from public,anon;
revoke all on function api.inventory_desktop_transfers(uuid,integer,integer) from public,anon;
revoke all on function api.inventory_desktop_counts(uuid,integer,integer) from public,anon;
revoke all on function api.inventory_desktop_serials(uuid,text,integer,integer) from public,anon;
revoke all on function api.inventory_desktop_create_transfer(uuid,text,uuid,uuid,text,jsonb) from public,anon;
revoke all on function api.inventory_desktop_transition_transfer(uuid,text,bigint,text) from public,anon;
revoke all on function api.inventory_desktop_create_count(uuid,text,uuid[]) from public,anon;
revoke all on function api.inventory_desktop_transition_count(uuid,text,bigint,text) from public,anon;

grant execute on function api.inventory_desktop_warehouses(uuid) to authenticated;
grant execute on function api.inventory_desktop_products(uuid,text,integer,integer) to authenticated;
grant execute on function api.inventory_desktop_stock(uuid,uuid,text,integer,integer) to authenticated;
grant execute on function api.inventory_desktop_movements(uuid,integer,integer) to authenticated;
grant execute on function api.inventory_desktop_reservations(uuid,integer,integer) to authenticated;
grant execute on function api.inventory_desktop_transfers(uuid,integer,integer) to authenticated;
grant execute on function api.inventory_desktop_counts(uuid,integer,integer) to authenticated;
grant execute on function api.inventory_desktop_serials(uuid,text,integer,integer) to authenticated;
grant execute on function api.inventory_desktop_create_transfer(uuid,text,uuid,uuid,text,jsonb) to authenticated;
grant execute on function api.inventory_desktop_transition_transfer(uuid,text,bigint,text) to authenticated;
grant execute on function api.inventory_desktop_create_count(uuid,text,uuid[]) to authenticated;
grant execute on function api.inventory_desktop_transition_count(uuid,text,bigint,text) to authenticated;
