\set ON_ERROR_STOP on

-- CYPMBX FASE 4 — Sales Quotations assertions
-- Keep this verifier domain-scoped: later Sales units add more tables to the same schema.
do $$
declare v_rls int; v_missing int;
begin
  select count(*) into v_missing from (values ('quotations'),('quotation_versions'),('quotation_version_lines')) x(name)
   where to_regclass('sales.'||x.name) is null;
  if v_missing<>0 then raise exception 'SALES_QUOTE_ASSERT: missing canonical quotation tables'; end if;

  select count(*) into v_rls
  from pg_class c
  join pg_namespace n on n.oid=c.relnamespace
  where c.relkind='r'
    and n.nspname='sales'
    and c.relname in ('quotations','quotation_versions','quotation_version_lines')
    and c.relrowsecurity;
  if v_rls<>3 then raise exception 'SALES_QUOTE_ASSERT: all quotation tables must have RLS, got %/3',v_rls; end if;

  if to_regclass('sales.customers') is not null then raise exception 'SALES_QUOTE_ASSERT: legacy sales.customers must not exist'; end if;
end $$;

do $$ declare v_bad int; begin
  select count(*) into v_bad
  from information_schema.role_table_grants
  where table_schema='sales'
    and table_name in ('quotations','quotation_versions','quotation_version_lines')
    and grantee in ('anon','authenticated','PUBLIC');
  if v_bad<>0 then raise exception 'SALES_QUOTE_ASSERT: browser grants exist on internal quotation tables'; end if;
end $$;

do $$ declare v_count int; v_links int; begin
  select count(*) into v_count from iam.permissions where code like 'SALES.QUOTATIONS.%' and status='ACTIVE';
  if v_count<>5 then raise exception 'SALES_QUOTE_ASSERT: expected 5 active quotation permissions, got %',v_count; end if;
  select count(*) into v_links
  from iam.role_permissions rp join iam.permissions p on p.id=rp.permission_id
  where rp.role_id='40000000-0000-0000-0000-000000000001' and rp.status='ACTIVE' and p.code like 'SALES.QUOTATIONS.%';
  if v_links<>5 then raise exception 'SALES_QUOTE_ASSERT: Super Admin quotation permission links incomplete, got %',v_links; end if;
end $$;

do $$ declare v_count int; begin
  select count(*) into v_count from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='sales' and p.proname in ('create_quotation','create_quotation_version','issue_quotation_version','cancel_quotation','requote') and p.prosecdef;
  if v_count<>5 then raise exception 'SALES_QUOTE_ASSERT: SECURITY DEFINER quotation command surface incomplete, got %',v_count; end if;
end $$;

do $$ declare v_count int; begin
  select count(*) into v_count from pg_trigger t join pg_class c on c.oid=t.tgrelid join pg_namespace n on n.oid=c.relnamespace
  where n.nspname='sales' and not t.tgisinternal and t.tgname in ('sales_quotation_versions_immutable','sales_quotation_lines_immutable','sales_quotation_versions_supersedes_guard');
  if v_count<>3 then raise exception 'SALES_QUOTE_ASSERT: quotation integrity trigger set incomplete, got %',v_count; end if;
end $$;

do $$ begin
  if to_regprocedure('api.my_sales_quotes(uuid,text,integer)') is null then raise exception 'SALES_QUOTE_ASSERT: curated read api.my_sales_quotes missing'; end if;
  if has_function_privilege('anon','api.my_sales_quotes(uuid,text,integer)','EXECUTE') then raise exception 'SALES_QUOTE_ASSERT: anon must not execute api.my_sales_quotes'; end if;
  if not has_function_privilege('authenticated','api.my_sales_quotes(uuid,text,integer)','EXECUTE') then raise exception 'SALES_QUOTE_ASSERT: authenticated execute missing for api.my_sales_quotes'; end if;
end $$;

do $$ begin
  if not exists(select 1 from pg_constraint where conname='sales_quotations_current_version_fkey' and convalidated) then raise exception 'SALES_QUOTE_ASSERT: quotation current-version FK missing'; end if;
  if not exists(select 1 from pg_constraint where conname='sales_quotation_versions_quote_version_uq' and convalidated) then raise exception 'SALES_QUOTE_ASSERT: quotation version uniqueness missing'; end if;
  if not exists(select 1 from pg_constraint where conname='sales_quote_lines_version_line_uq' and convalidated) then raise exception 'SALES_QUOTE_ASSERT: quotation line uniqueness missing'; end if;
end $$;

select 'SALES_QUOTATION_ASSERTIONS_PASS' as result;
