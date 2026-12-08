-- CYPMBX FASE 4 — Sales Quotations security and curated read

revoke all on all tables in schema sales from public,anon,authenticated;
revoke all on all sequences in schema sales from public,anon,authenticated;
revoke all on all functions in schema sales from public,anon,authenticated;

do $$ declare r record; begin
  for r in select c.relname table_name from pg_class c join pg_namespace n on n.oid=c.relnamespace where c.relkind='r' and n.nspname='sales'
  loop execute format('alter table sales.%I enable row level security',r.table_name); end loop;
end $$;

-- Backend reads are allowed; quotation lifecycle writes stay command-driven.
grant select on all tables in schema sales to app_api;
revoke insert,update,delete on all tables in schema sales from app_api;

do $$ declare r record; p text; begin
  for r in select c.relname table_name from pg_class c join pg_namespace n on n.oid=c.relnamespace where c.relkind='r' and n.nspname='sales'
  loop p:='app_api_read_sales_'||r.table_name; execute format('create policy %I on sales.%I for select to app_api using (true)',p,r.table_name); end loop;
end $$;

create or replace function api.my_sales_quotes(p_business_unit_id uuid,p_status text default null,p_limit int default 100)
returns table(
  quotation_id uuid,quotation_number text,quotation_status text,party_id uuid,party_name text,
  seller_profile_id uuid,current_version_id uuid,version_no integer,version_status text,currency_code text,
  commercial_mode text,total numeric,created_at timestamptz,issued_at timestamptz
)
language plpgsql stable security definer set search_path=''
as $$ begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('SALES.QUOTATIONS.READ',null,p_business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if p_status is not null and p_status not in ('ACTIVE','CANCELLED','CONVERTED') then raise exception 'QUOTE_STATUS_INVALID'; end if;
  return query
    select q.id,q.quotation_number,q.status,q.party_id,p.display_name,q.seller_profile_id,
           q.current_version_id,v.version_no,v.status,v.currency_code,v.commercial_mode,v.total,q.created_at,v.issued_at
    from sales.quotations q
    join customer.parties p on p.id=q.party_id
    join commercial.seller_profiles sp on sp.id=q.seller_profile_id
    left join sales.quotation_versions v on v.id=q.current_version_id
    where q.business_unit_id=p_business_unit_id
      and sp.user_id=auth.uid()
      and (p_status is null or q.status=p_status)
    order by q.created_at desc
    limit greatest(1,least(p_limit,500));
end $$;
revoke all on function api.my_sales_quotes(uuid,text,int) from public,anon;
grant execute on function api.my_sales_quotes(uuid,text,int) to authenticated;

alter default privileges in schema sales revoke all on tables from public,anon,authenticated;
alter default privileges in schema sales revoke all on functions from public,anon,authenticated;
