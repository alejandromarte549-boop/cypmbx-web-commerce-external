-- CYPMBX D3-01 — CYP Comercial / Inventario / Categorías
-- Curated category management. Browser remains closed to inventory.*.

create or replace function api.inventory_desktop_category_list(
  p_business_unit_id uuid
)
returns table(
  category_id uuid,
  parent_category_id uuid,
  parent_name text,
  code text,
  name text,
  description text,
  status text,
  sort_order integer,
  version_no bigint
)
language plpgsql
stable
security definer
set search_path=''
as $$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('INVENTORY.READ',null,p_business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;

  return query
  select c.id,c.parent_category_id,p.name::text,c.code::text,c.name::text,c.description::text,c.status::text,c.sort_order,c.version_no
  from inventory.product_categories c
  left join inventory.product_categories p on p.id=c.parent_category_id
  where c.business_unit_id=p_business_unit_id
  order by c.sort_order,c.name,c.code;
end $$;

create or replace function api.inventory_desktop_category_detail(
  p_category_id uuid
)
returns jsonb
language plpgsql
stable
security definer
set search_path=''
as $$
declare
  v_row inventory.product_categories%rowtype;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_row from inventory.product_categories where id=p_category_id;
  if v_row.id is null then raise exception 'CATEGORY_NOT_FOUND'; end if;
  if not iam.has_permission('INVENTORY.READ',null,v_row.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;

  return jsonb_build_object(
    'category_id',v_row.id,
    'business_unit_id',v_row.business_unit_id,
    'parent_category_id',v_row.parent_category_id,
    'code',v_row.code,
    'name',v_row.name,
    'description',v_row.description,
    'status',v_row.status,
    'sort_order',v_row.sort_order,
    'version_no',v_row.version_no,
    'created_at',v_row.created_at,
    'updated_at',v_row.updated_at
  );
end $$;

create or replace function api.inventory_desktop_category_create(
  p_business_unit_id uuid,
  p_code text,
  p_name text,
  p_description text default null,
  p_parent_category_id uuid default null,
  p_sort_order integer default 100
)
returns uuid
language plpgsql
security definer
set search_path=''
as $$
declare
  v_actor uuid:=auth.uid();
  v_id uuid;
  v_code text:=upper(nullif(btrim(coalesce(p_code,'')),''));
  v_name text:=nullif(btrim(coalesce(p_name,'')),'');
  v_parent_bu uuid;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('INVENTORY.MANAGE',null,p_business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if v_code is null or length(v_code)>80 then raise exception 'VALIDATION_ERROR: code'; end if;
  if v_name is null or length(v_name)>180 then raise exception 'VALIDATION_ERROR: name'; end if;
  if coalesce(p_sort_order,100)<0 then raise exception 'VALIDATION_ERROR: sort_order'; end if;

  if p_parent_category_id is not null then
    select business_unit_id into v_parent_bu from inventory.product_categories where id=p_parent_category_id;
    if v_parent_bu is null then raise exception 'PARENT_CATEGORY_NOT_FOUND'; end if;
    if v_parent_bu<>p_business_unit_id then raise exception 'PARENT_CATEGORY_SCOPE_MISMATCH'; end if;
  end if;

  insert into inventory.product_categories(
    business_unit_id,parent_category_id,code,name,description,status,sort_order,created_by
  ) values (
    p_business_unit_id,p_parent_category_id,v_code,v_name,nullif(btrim(coalesce(p_description,'')),''),'ACTIVE',coalesce(p_sort_order,100),v_actor
  ) returning id into v_id;

  return v_id;
exception
  when unique_violation then raise exception 'CATEGORY_CODE_ALREADY_EXISTS';
end $$;

create or replace function api.inventory_desktop_category_update(
  p_category_id uuid,
  p_expected_version_no bigint,
  p_code text,
  p_name text,
  p_description text default null,
  p_parent_category_id uuid default null,
  p_sort_order integer default 100,
  p_status text default 'ACTIVE'
)
returns jsonb
language plpgsql
security definer
set search_path=''
as $$
declare
  v_actor uuid:=auth.uid();
  v_row inventory.product_categories%rowtype;
  v_code text:=upper(nullif(btrim(coalesce(p_code,'')),''));
  v_name text:=nullif(btrim(coalesce(p_name,'')),'');
  v_status text:=upper(nullif(btrim(coalesce(p_status,'')),''));
  v_parent_bu uuid;
  v_cycle boolean:=false;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_row from inventory.product_categories where id=p_category_id;
  if v_row.id is null then raise exception 'CATEGORY_NOT_FOUND'; end if;
  if not iam.has_permission('INVENTORY.MANAGE',null,v_row.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if v_row.version_no<>p_expected_version_no then raise exception 'VERSION_CONFLICT'; end if;
  if v_code is null or length(v_code)>80 then raise exception 'VALIDATION_ERROR: code'; end if;
  if v_name is null or length(v_name)>180 then raise exception 'VALIDATION_ERROR: name'; end if;
  if v_status not in ('ACTIVE','INACTIVE') then raise exception 'VALIDATION_ERROR: status'; end if;
  if coalesce(p_sort_order,100)<0 then raise exception 'VALIDATION_ERROR: sort_order'; end if;
  if p_parent_category_id=p_category_id then raise exception 'CATEGORY_CYCLE'; end if;

  if p_parent_category_id is not null then
    select business_unit_id into v_parent_bu from inventory.product_categories where id=p_parent_category_id;
    if v_parent_bu is null then raise exception 'PARENT_CATEGORY_NOT_FOUND'; end if;
    if v_parent_bu<>v_row.business_unit_id then raise exception 'PARENT_CATEGORY_SCOPE_MISMATCH'; end if;

    with recursive descendants as (
      select c.id from inventory.product_categories c where c.parent_category_id=p_category_id
      union all
      select c.id from inventory.product_categories c join descendants d on c.parent_category_id=d.id
    )
    select exists(select 1 from descendants where id=p_parent_category_id) into v_cycle;
    if v_cycle then raise exception 'CATEGORY_CYCLE'; end if;
  end if;

  update inventory.product_categories
     set parent_category_id=p_parent_category_id,
         code=v_code,
         name=v_name,
         description=nullif(btrim(coalesce(p_description,'')),''),
         status=v_status,
         sort_order=coalesce(p_sort_order,100),
         updated_at=now(),
         updated_by=v_actor,
         version_no=version_no+1
   where id=p_category_id and version_no=p_expected_version_no;
  if not found then raise exception 'VERSION_CONFLICT'; end if;

  return api.inventory_desktop_category_detail(p_category_id);
exception
  when unique_violation then raise exception 'CATEGORY_CODE_ALREADY_EXISTS';
end $$;

revoke all on function api.inventory_desktop_category_list(uuid) from public,anon;
revoke all on function api.inventory_desktop_category_detail(uuid) from public,anon;
revoke all on function api.inventory_desktop_category_create(uuid,text,text,text,uuid,integer) from public,anon;
revoke all on function api.inventory_desktop_category_update(uuid,bigint,text,text,text,uuid,integer,text) from public,anon;

grant execute on function api.inventory_desktop_category_list(uuid) to authenticated;
grant execute on function api.inventory_desktop_category_detail(uuid) to authenticated;
grant execute on function api.inventory_desktop_category_create(uuid,text,text,text,uuid,integer) to authenticated;
grant execute on function api.inventory_desktop_category_update(uuid,bigint,text,text,text,uuid,integer,text) to authenticated;
