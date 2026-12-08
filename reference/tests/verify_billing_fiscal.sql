\set ON_ERROR_STOP on

DO $$
DECLARE v_count int;
BEGIN
  select count(*) into v_count
  from information_schema.tables
  where table_schema='billing'
    and table_name in ('fiscal_document_types','fiscal_sequences','fiscal_authorizations','invoices','invoice_lines','invoice_serial_links','adjustment_documents');
  if v_count<>7 then raise exception 'expected 7 Billing/Fiscal foundation tables, got %',v_count; end if;

  select count(*) into v_count
  from pg_class c join pg_namespace n on n.oid=c.relnamespace
  where n.nspname='billing' and c.relname in ('fiscal_document_types','fiscal_sequences','fiscal_authorizations','invoices','invoice_lines','invoice_serial_links','adjustment_documents') and c.relrowsecurity;
  if v_count<>7 then raise exception 'expected RLS on 7 Billing/Fiscal foundation tables, got %',v_count; end if;

  select count(*) into v_count from iam.permissions
  where code in ('BILLING.INVOICES.READ','BILLING.INVOICES.ISSUE','BILLING.FISCAL.READ','BILLING.FISCAL.MANAGE','BILLING.ADJUSTMENTS.READ','BILLING.ADJUSTMENTS.MANAGE') and status='ACTIVE';
  if v_count<>6 then raise exception 'expected 6 Billing foundation permissions, got %',v_count; end if;

  select count(*) into v_count
  from iam.role_permissions rp join iam.permissions p on p.id=rp.permission_id
  where rp.role_id='40000000-0000-0000-0000-000000000001' and rp.status='ACTIVE'
    and p.code in ('BILLING.INVOICES.READ','BILLING.INVOICES.ISSUE','BILLING.FISCAL.READ','BILLING.FISCAL.MANAGE','BILLING.ADJUSTMENTS.READ','BILLING.ADJUSTMENTS.MANAGE');
  if v_count<>6 then raise exception 'expected 6 Super Admin Billing links, got %',v_count; end if;

  select count(*) into v_count
  from information_schema.role_table_grants
  where table_schema='billing' and grantee in ('anon','authenticated');
  if v_count<>0 then raise exception 'browser roles have direct Billing table grants: %',v_count; end if;

  select count(*) into v_count
  from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='billing' and p.proname='issue_invoice' and p.prosecdef;
  if v_count<>1 then raise exception 'billing.issue_invoice SECURITY DEFINER missing'; end if;

  select count(*) into v_count
  from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='api' and p.proname='cashier_pending_orders' and p.prosecdef;
  if v_count<>1 then raise exception 'api.cashier_pending_orders missing'; end if;

  if has_function_privilege('anon','api.cashier_pending_orders(uuid,integer)','EXECUTE') then
    raise exception 'anon must not execute api.cashier_pending_orders';
  end if;
  if not has_function_privilege('authenticated','api.cashier_pending_orders(uuid,integer)','EXECUTE') then
    raise exception 'authenticated must execute api.cashier_pending_orders';
  end if;

  if not exists(select 1 from pg_indexes where schemaname='billing' and indexname='billing_invoice_one_active_per_order_idx') then
    raise exception 'active invoice uniqueness index missing';
  end if;

  if not exists(select 1 from pg_trigger where tgname='billing_invoices_immutable' and not tgisinternal) then
    raise exception 'invoice immutability trigger missing';
  end if;
  if not exists(select 1 from pg_trigger where tgname='billing_invoice_lines_immutable' and not tgisinternal) then
    raise exception 'invoice line immutability trigger missing';
  end if;
END $$;

SELECT 'BILLING_FISCAL_FOUNDATION_ASSERTIONS_PASS' AS result;
