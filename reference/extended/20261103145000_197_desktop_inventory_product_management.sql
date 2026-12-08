-- CYPMBX D3-01A — CYP Comercial / Productos
-- Product master management remains private in inventory.* and is exposed to Desktop only through curated api.* RPCs.

create or replace function inventory.create_product(
  p_business_unit_id uuid,
  p_sku text,
  p_name text,
  p_description text,
  p_product_type text,
  p_category_id uuid,
  p_uom_id uuid,
  p_serialized boolean default false,
  p_lot_tracked boolean default false,
  p_tax_category_code text default null
)
returns uuid
language plpgsql
security definer
set search_path=''
as $$
declare
  v_actor uuid:=iam.current_actor_user_id();
  v_id uuid;
  v_sku text:=nullif(btrim(coalesce(p_sku,'')),'');
  v_name text:=nullif(btrim(coalesce(p_name,'')),'');
  v_type text:=upper(nullif(btrim(coalesce(p_product_type,'')),''));
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('INVENTORY.MANAGE',null,p_business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if v_sku is null or length(v_sku)>120 then raise exception 'VALIDATION_ERROR: sku'; end if;
  if v_name is null or length(v_name)>240 then raise exception 'VALIDATION_ERROR: name'; end if;
  if v_type not in ('STOCK','SERVICE','NON_STOCK') then raise exception 'VALIDATION_ERROR: product_type'; end if;
  if v_type='SERVICE' and (coalesce(p_serialized,false) or coalesce(p_lot_tracked,false)) then raise exception 'VALIDATION_ERROR: service_tracking'; end if;
  if not exists(select 1 from inventory.units_of_measure u where u.id=p_uom_id and u.status='ACTIVE') then raise exception 'VALIDATION_ERROR: uom_id'; end if;
  if p_category_id is not null and not exists(select 1 from inventory.product_categories c where c.id=p_category_id and c.business_unit_id=p_business_unit_id and c.status='ACTIVE') then raise exception 'VALIDATION_ERROR: category_id'; end if;

  insert into inventory.products(
    business_unit_id,category_id,uom_id,sku,name,description,product_type,serialized,lot_tracked,tax_category_code,status,created_by
  ) values (
    p_business_unit_id,p_category_id,p_uom_id,v_sku,v_name,nullif(btrim(coalesce(p_description,'')),''),v_type,
    coalesce(p_serialized,false),coalesce(p_lot_tracked,false),nullif(btrim(coalesce(p_tax_category_code,'')),''),'ACTIVE',v_actor
  ) returning id into v_id;
  return v_id;
exception when unique_violation then
  raise exception 'DUPLICATE_SKU';
end $$;

create or replace function inventory.update_product(
  p_product_id uuid,
  p_expected_version_no bigint,
  p_sku text,
  p_name text,
  p_description text,
  p_product_type text,
  p_category_id uuid,
  p_uom_id uuid,
  p_serialized boolean,
  p_lot_tracked boolean,
  p_tax_category_code text,
  p_status text
)
returns bigint
language plpgsql
security definer
set search_path=''
as $$
declare
  v_actor uuid:=iam.current_actor_user_id();
  v_bu uuid;
  v_sku text:=nullif(btrim(coalesce(p_sku,'')),'');
  v_name text:=nullif(btrim(coalesce(p_name,'')),'');
  v_type text:=upper(nullif(btrim(coalesce(p_product_type,'')),''));
  v_status text:=upper(nullif(btrim(coalesce(p_status,'')),''));
  v_version bigint;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select business_unit_id into v_bu from inventory.products where id=p_product_id;
  if v_bu is null then raise exception 'PRODUCT_NOT_FOUND'; end if;
  if not iam.has_permission('INVENTORY.MANAGE',null,v_bu,null) then raise exception 'PERMISSION_DENIED'; end if;
  if v_sku is null or length(v_sku)>120 then raise exception 'VALIDATION_ERROR: sku'; end if;
  if v_name is null or length(v_name)>240 then raise exception 'VALIDATION_ERROR: name'; end if;
  if v_type not in ('STOCK','SERVICE','NON_STOCK') then raise exception 'VALIDATION_ERROR: product_type'; end if;
  if v_status not in ('ACTIVE','INACTIVE','ARCHIVED') then raise exception 'VALIDATION_ERROR: status'; end if;
  if v_type='SERVICE' and (coalesce(p_serialized,false) or coalesce(p_lot_tracked,false)) then raise exception 'VALIDATION_ERROR: service_tracking'; end if;
  if not exists(select 1 from inventory.units_of_measure u where u.id=p_uom_id and u.status='ACTIVE') then raise exception 'VALIDATION_ERROR: uom_id'; end if;
  if p_category_id is not null and not exists(select 1 from inventory.product_categories c where c.id=p_category_id and c.business_unit_id=v_bu and c.status='ACTIVE') then raise exception 'VALIDATION_ERROR: category_id'; end if;

  update inventory.products
     set category_id=p_category_id,
         uom_id=p_uom_id,
         sku=v_sku,
         name=v_name,
         description=nullif(btrim(coalesce(p_description,'')),''),
         product_type=v_type,
         serialized=coalesce(p_serialized,false),
         lot_tracked=coalesce(p_lot_tracked,false),
         tax_category_code=nullif(btrim(coalesce(p_tax_category_code,'')),''),
         status=v_status,
         updated_at=now(),
         updated_by=v_actor,
         version_no=version_no+1
   where id=p_product_id and version_no=p_expected_version_no
   returning version_no into v_version;
  if v_version is null then raise exception 'VERSION_CONFLICT'; end if;
  return v_version;
exception when unique_violation then
  raise exception 'DUPLICATE_SKU';
end $$;

create or replace function api.inventory_desktop_product_categories(p_business_unit_id uuid)
returns table(category_id uuid,code text,name text,parent_category_id uuid,status text,sort_order integer)
language plpgsql
stable
security definer
set search_path=''
as $$
begin
  if iam.current_actor_user_id() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('INVENTORY.READ',null,p_business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  return query
  select c.id,c.code,c.name,c.parent_category_id,c.status,c.sort_order
  from inventory.product_categories c
  where c.business_unit_id=p_business_unit_id and c.status='ACTIVE'
  order by c.sort_order,c.name;
end $$;

create or replace function api.inventory_desktop_uom_catalog()
returns table(uom_id uuid,code text,name text,symbol text,decimal_allowed boolean,precision_scale smallint,status text)
language plpgsql
stable
security definer
set search_path=''
as $$
begin
  if iam.current_actor_user_id() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('INVENTORY.READ',null,null,null) and not iam.has_permission('INVENTORY.READ',null,(select id from platform.business_units where code='CYP' limit 1),null) then raise exception 'PERMISSION_DENIED'; end if;
  return query
  select u.id,u.code,u.name,u.symbol,u.decimal_allowed,u.precision_scale,u.status
  from inventory.units_of_measure u
  where u.status='ACTIVE'
  order by u.name;
end $$;

create or replace function api.inventory_desktop_product_detail(p_product_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path=''
as $$
declare
  v_bu uuid;
  v_result jsonb;
begin
  if iam.current_actor_user_id() is null then raise exception 'AUTH_REQUIRED'; end if;
  select business_unit_id into v_bu from inventory.products where id=p_product_id;
  if v_bu is null then raise exception 'PRODUCT_NOT_FOUND'; end if;
  if not iam.has_permission('INVENTORY.READ',null,v_bu,null) then raise exception 'PERMISSION_DENIED'; end if;

  select jsonb_build_object(
    'product_id',p.id,'business_unit_id',p.business_unit_id,'category_id',p.category_id,'category_name',c.name,
    'uom_id',p.uom_id,'uom_code',u.code,'uom_name',u.name,'sku',p.sku,'name',p.name,'description',p.description,
    'product_type',p.product_type,'serialized',p.serialized,'lot_tracked',p.lot_tracked,'tax_category_code',p.tax_category_code,
    'status',p.status,'version_no',p.version_no,'created_at',p.created_at,'updated_at',p.updated_at
  ) into v_result
  from inventory.products p
  left join inventory.product_categories c on c.id=p.category_id
  join inventory.units_of_measure u on u.id=p.uom_id
  where p.id=p_product_id;
  return v_result;
end $$;

create or replace function api.inventory_desktop_product_create(
  p_business_unit_id uuid,p_sku text,p_name text,p_description text,p_product_type text,p_category_id uuid,p_uom_id uuid,
  p_serialized boolean default false,p_lot_tracked boolean default false,p_tax_category_code text default null
)
returns uuid
language plpgsql
security definer
set search_path=''
as $$
begin
  return inventory.create_product(p_business_unit_id,p_sku,p_name,p_description,p_product_type,p_category_id,p_uom_id,p_serialized,p_lot_tracked,p_tax_category_code);
end $$;

create or replace function api.inventory_desktop_product_update(
  p_product_id uuid,p_expected_version_no bigint,p_sku text,p_name text,p_description text,p_product_type text,p_category_id uuid,p_uom_id uuid,
  p_serialized boolean,p_lot_tracked boolean,p_tax_category_code text,p_status text
)
returns bigint
language plpgsql
security definer
set search_path=''
as $$
begin
  return inventory.update_product(p_product_id,p_expected_version_no,p_sku,p_name,p_description,p_product_type,p_category_id,p_uom_id,p_serialized,p_lot_tracked,p_tax_category_code,p_status);
end $$;

revoke all on function inventory.create_product(uuid,text,text,text,text,uuid,uuid,boolean,boolean,text) from public,anon,authenticated;
revoke all on function inventory.update_product(uuid,bigint,text,text,text,text,uuid,uuid,boolean,boolean,text,text) from public,anon,authenticated;
revoke all on function api.inventory_desktop_product_categories(uuid) from public,anon;
revoke all on function api.inventory_desktop_uom_catalog() from public,anon;
revoke all on function api.inventory_desktop_product_detail(uuid) from public,anon;
revoke all on function api.inventory_desktop_product_create(uuid,text,text,text,text,uuid,uuid,boolean,boolean,text) from public,anon;
revoke all on function api.inventory_desktop_product_update(uuid,bigint,text,text,text,text,uuid,uuid,boolean,boolean,text,text) from public,anon;
grant execute on function api.inventory_desktop_product_categories(uuid) to authenticated;
grant execute on function api.inventory_desktop_uom_catalog() to authenticated;
grant execute on function api.inventory_desktop_product_detail(uuid) to authenticated;
grant execute on function api.inventory_desktop_product_create(uuid,text,text,text,text,uuid,uuid,boolean,boolean,text) to authenticated;
grant execute on function api.inventory_desktop_product_update(uuid,bigint,text,text,text,text,uuid,uuid,boolean,boolean,text,text) to authenticated;
