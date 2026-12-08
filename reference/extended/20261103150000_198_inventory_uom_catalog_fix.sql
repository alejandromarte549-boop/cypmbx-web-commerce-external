-- CYPMBX D3-01A — fix ambiguous output-column reference in UOM catalog.

create or replace function api.inventory_desktop_uom_catalog()
returns table(
  uom_id uuid,
  code text,
  name text,
  symbol text,
  decimal_allowed boolean,
  precision_scale smallint,
  status text
)
language plpgsql
stable
security definer
set search_path=''
as $$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('INVENTORY.READ',null,null,null)
     and not iam.has_permission(
       'INVENTORY.READ',
       null,
       (select bu.id from platform.business_units bu where bu.code='CYP' limit 1),
       null
     )
  then raise exception 'PERMISSION_DENIED'; end if;

  return query
  select u.id,u.code,u.name,u.symbol,u.decimal_allowed,u.precision_scale,u.status
  from inventory.units_of_measure u
  where u.status='ACTIVE'
  order by u.name,u.code;
end $$;

revoke all on function api.inventory_desktop_uom_catalog() from public,anon;
grant execute on function api.inventory_desktop_uom_catalog() to authenticated;
