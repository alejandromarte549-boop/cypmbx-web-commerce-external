-- CYPMBX D3-R02A — Procurement Desktop / Suppliers
-- Supplier master remains private in procurement.*; Desktop uses curated api.* RPCs only.

create or replace function api.procurement_desktop_suppliers(
  p_business_unit_id uuid,
  p_search text default null,
  p_status text default null,
  p_limit integer default 200,
  p_offset integer default 0
)
returns table(
  supplier_id uuid,
  party_id uuid,
  display_name text,
  party_type text,
  supplier_code text,
  status text,
  payment_terms_days integer,
  default_payment_mode text,
  preferred boolean,
  risk_flag boolean,
  notes text,
  version_no bigint
)
language plpgsql stable security definer set search_path=''
as $$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('PROCUREMENT.READ',null,p_business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if p_status is not null and upper(p_status) not in ('ACTIVE','INACTIVE','BLOCKED') then raise exception 'VALIDATION_ERROR: status'; end if;

  return query
  select s.id,s.party_id,p.display_name,p.party_type,s.supplier_code,s.status,s.payment_terms_days,
         s.default_payment_mode,s.preferred,s.risk_flag,s.notes,s.version_no
  from procurement.suppliers s
  join customer.parties p on p.id=customer.resolve_party_id(s.party_id)
  where s.business_unit_id=p_business_unit_id
    and (p_status is null or s.status=upper(p_status))
    and (
      nullif(btrim(coalesce(p_search,'')),'') is null
      or s.supplier_code ilike '%'||btrim(p_search)||'%'
      or p.display_name ilike '%'||btrim(p_search)||'%'
    )
  order by s.preferred desc,p.display_name,s.supplier_code
  limit greatest(1,least(coalesce(p_limit,200),500))
  offset greatest(coalesce(p_offset,0),0);
end $$;

create or replace function api.procurement_desktop_supplier_detail(p_supplier_id uuid)
returns jsonb
language plpgsql stable security definer set search_path=''
as $$
declare
  v_bu uuid;
  v_result jsonb;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  select business_unit_id into v_bu from procurement.suppliers where id=p_supplier_id;
  if v_bu is null then raise exception 'SUPPLIER_NOT_FOUND'; end if;
  if not iam.has_permission('PROCUREMENT.READ',null,v_bu,null) then raise exception 'PERMISSION_DENIED'; end if;

  select jsonb_build_object(
    'supplier_id',s.id,'party_id',s.party_id,'display_name',p.display_name,'party_type',p.party_type,
    'supplier_code',s.supplier_code,'status',s.status,'payment_terms_days',s.payment_terms_days,
    'default_payment_mode',s.default_payment_mode,'preferred',s.preferred,'risk_flag',s.risk_flag,
    'notes',s.notes,'version_no',s.version_no
  )
  into v_result
  from procurement.suppliers s
  join customer.parties p on p.id=customer.resolve_party_id(s.party_id)
  where s.id=p_supplier_id;
  return v_result;
end $$;

create or replace function api.procurement_desktop_party_lookup(
  p_business_unit_id uuid,
  p_query text,
  p_limit integer default 20
)
returns table(party_id uuid,display_name text,party_type text)
language plpgsql stable security definer set search_path=''
as $$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('PROCUREMENT.MANAGE',null,p_business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if length(btrim(coalesce(p_query,'')))<2 then raise exception 'VALIDATION_ERROR: query too short'; end if;

  return query
  select p.id,p.display_name,p.party_type
  from customer.customer_profiles cp
  join customer.parties p on p.id=customer.resolve_party_id(cp.party_id)
  where cp.business_unit_id=p_business_unit_id
    and cp.status='ACTIVE'
    and p.status='ACTIVE'
    and p.display_name ilike '%'||btrim(p_query)||'%'
  order by p.display_name,p.id
  limit greatest(1,least(coalesce(p_limit,20),100));
end $$;

create or replace function api.procurement_desktop_supplier_create(
  p_business_unit_id uuid,
  p_party_id uuid,
  p_supplier_code text,
  p_payment_terms_days integer default 0,
  p_default_payment_mode text default 'CASH',
  p_preferred boolean default false,
  p_risk_flag boolean default false,
  p_notes text default null
)
returns uuid
language plpgsql security definer set search_path=''
as $$
declare
  v_actor uuid:=auth.uid();
  v_id uuid;
  v_code text:=upper(nullif(btrim(coalesce(p_supplier_code,'')),''));
  v_mode text:=upper(nullif(btrim(coalesce(p_default_payment_mode,'')),''));
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('PROCUREMENT.MANAGE',null,p_business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if v_code is null or length(v_code)>80 then raise exception 'VALIDATION_ERROR: supplier_code'; end if;
  if coalesce(p_payment_terms_days,0)<0 then raise exception 'VALIDATION_ERROR: payment_terms_days'; end if;
  if v_mode not in ('CASH','CREDIT','CONSIGNMENT') then raise exception 'VALIDATION_ERROR: default_payment_mode'; end if;
  if not exists(
    select 1
    from customer.customer_profiles cp
    join customer.parties p on p.id=customer.resolve_party_id(cp.party_id)
    where cp.business_unit_id=p_business_unit_id and cp.status='ACTIVE' and p.status='ACTIVE' and p.id=customer.resolve_party_id(p_party_id)
  ) then raise exception 'PARTY_NOT_AVAILABLE_FOR_BUSINESS_UNIT'; end if;

  insert into procurement.suppliers(
    business_unit_id,party_id,supplier_code,status,payment_terms_days,default_payment_mode,preferred,risk_flag,notes,created_by
  ) values(
    p_business_unit_id,customer.resolve_party_id(p_party_id),v_code,'ACTIVE',coalesce(p_payment_terms_days,0),v_mode,
    coalesce(p_preferred,false),coalesce(p_risk_flag,false),nullif(btrim(coalesce(p_notes,'')),''),v_actor
  ) returning id into v_id;
  return v_id;
exception
  when unique_violation then raise exception 'SUPPLIER_ALREADY_EXISTS';
end $$;

create or replace function api.procurement_desktop_supplier_update(
  p_supplier_id uuid,
  p_expected_version_no bigint,
  p_supplier_code text,
  p_payment_terms_days integer,
  p_default_payment_mode text,
  p_preferred boolean,
  p_risk_flag boolean,
  p_notes text,
  p_status text
)
returns bigint
language plpgsql security definer set search_path=''
as $$
declare
  v_actor uuid:=auth.uid();
  v_bu uuid;
  v_code text:=upper(nullif(btrim(coalesce(p_supplier_code,'')),''));
  v_mode text:=upper(nullif(btrim(coalesce(p_default_payment_mode,'')),''));
  v_status text:=upper(nullif(btrim(coalesce(p_status,'')),''));
  v_version bigint;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select business_unit_id into v_bu from procurement.suppliers where id=p_supplier_id;
  if v_bu is null then raise exception 'SUPPLIER_NOT_FOUND'; end if;
  if not iam.has_permission('PROCUREMENT.MANAGE',null,v_bu,null) then raise exception 'PERMISSION_DENIED'; end if;
  if v_code is null or length(v_code)>80 then raise exception 'VALIDATION_ERROR: supplier_code'; end if;
  if coalesce(p_payment_terms_days,0)<0 then raise exception 'VALIDATION_ERROR: payment_terms_days'; end if;
  if v_mode not in ('CASH','CREDIT','CONSIGNMENT') then raise exception 'VALIDATION_ERROR: default_payment_mode'; end if;
  if v_status not in ('ACTIVE','INACTIVE','BLOCKED') then raise exception 'VALIDATION_ERROR: status'; end if;

  update procurement.suppliers
     set supplier_code=v_code,
         payment_terms_days=coalesce(p_payment_terms_days,0),
         default_payment_mode=v_mode,
         preferred=coalesce(p_preferred,false),
         risk_flag=coalesce(p_risk_flag,false),
         notes=nullif(btrim(coalesce(p_notes,'')),''),
         status=v_status,
         updated_at=now(),
         updated_by=v_actor,
         version_no=version_no+1
   where id=p_supplier_id and version_no=p_expected_version_no
   returning version_no into v_version;
  if v_version is null then raise exception 'VERSION_CONFLICT'; end if;
  return v_version;
exception
  when unique_violation then raise exception 'SUPPLIER_ALREADY_EXISTS';
end $$;

revoke all on function api.procurement_desktop_suppliers(uuid,text,text,integer,integer) from public,anon;
revoke all on function api.procurement_desktop_supplier_detail(uuid) from public,anon;
revoke all on function api.procurement_desktop_party_lookup(uuid,text,integer) from public,anon;
revoke all on function api.procurement_desktop_supplier_create(uuid,uuid,text,integer,text,boolean,boolean,text) from public,anon;
revoke all on function api.procurement_desktop_supplier_update(uuid,bigint,text,integer,text,boolean,boolean,text,text) from public,anon;

grant execute on function api.procurement_desktop_suppliers(uuid,text,text,integer,integer) to authenticated;
grant execute on function api.procurement_desktop_supplier_detail(uuid) to authenticated;
grant execute on function api.procurement_desktop_party_lookup(uuid,text,integer) to authenticated;
grant execute on function api.procurement_desktop_supplier_create(uuid,uuid,text,integer,text,boolean,boolean,text) to authenticated;
grant execute on function api.procurement_desktop_supplier_update(uuid,bigint,text,integer,text,boolean,boolean,text,text) to authenticated;
