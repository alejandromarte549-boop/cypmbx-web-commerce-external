\set ON_ERROR_STOP on

DO $$
DECLARE v_count int;
BEGIN
  select count(*) into v_count from information_schema.tables
  where table_schema='billing' and table_name in ('payments','payment_tenders','payment_applications','payment_reversals');
  if v_count<>4 then raise exception 'BILLING_PAYMENT_ASSERT: expected 4 payment tables, got %',v_count; end if;

  select count(*) into v_count from pg_class c join pg_namespace n on n.oid=c.relnamespace
  where n.nspname='billing' and c.relname in ('payments','payment_tenders','payment_applications','payment_reversals') and c.relrowsecurity;
  if v_count<>4 then raise exception 'BILLING_PAYMENT_ASSERT: expected RLS on 4 payment tables, got %',v_count; end if;

  select count(*) into v_count from information_schema.role_table_grants
  where table_schema='billing' and table_name in ('payments','payment_tenders','payment_applications','payment_reversals') and grantee in ('anon','authenticated');
  if v_count<>0 then raise exception 'BILLING_PAYMENT_ASSERT: browser roles have direct payment table grants: %',v_count; end if;

  select count(*) into v_count from iam.permissions where code like 'BILLING.PAYMENTS.%' and status='ACTIVE';
  if v_count<>6 then raise exception 'BILLING_PAYMENT_ASSERT: expected 6 payment permissions, got %',v_count; end if;

  select count(*) into v_count from iam.role_permissions rp join iam.permissions p on p.id=rp.permission_id
  where rp.role_id='40000000-0000-0000-0000-000000000001' and rp.status='ACTIVE' and p.code like 'BILLING.PAYMENTS.%';
  if v_count<>6 then raise exception 'BILLING_PAYMENT_ASSERT: expected 6 Super Admin payment links, got %',v_count; end if;

  select count(*) into v_count from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='billing' and p.proname in ('receive_payment','verify_payment','reject_payment','apply_payment','reverse_payment') and p.prosecdef;
  if v_count<>5 then raise exception 'BILLING_PAYMENT_ASSERT: expected 5 payment SECURITY DEFINER commands, got %',v_count; end if;

  select count(*) into v_count from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='api' and p.proname='billing_invoice_balances' and p.prosecdef;
  if v_count<>1 then raise exception 'BILLING_PAYMENT_ASSERT: api.billing_invoice_balances missing'; end if;
  if has_function_privilege('anon','api.billing_invoice_balances(uuid,uuid,integer)','EXECUTE') then raise exception 'BILLING_PAYMENT_ASSERT: anon must not execute billing_invoice_balances'; end if;
  if not has_function_privilege('authenticated','api.billing_invoice_balances(uuid,uuid,integer)','EXECUTE') then raise exception 'BILLING_PAYMENT_ASSERT: authenticated must execute billing_invoice_balances'; end if;

  if not exists(select 1 from pg_trigger where tgname='billing_payments_update_guard' and not tgisinternal) then raise exception 'BILLING_PAYMENT_ASSERT: payment state guard missing'; end if;
  if not exists(select 1 from pg_trigger where tgname='billing_payment_applications_append_only' and not tgisinternal) then raise exception 'BILLING_PAYMENT_ASSERT: application append-only guard missing'; end if;
  if not exists(select 1 from pg_indexes where schemaname='billing' and indexname='billing_payment_application_single_reversal_uq') then raise exception 'BILLING_PAYMENT_ASSERT: application single-reversal guard missing'; end if;

  select count(*) into v_count from information_schema.tables where table_schema='billing';
  if v_count<>11 then raise exception 'BILLING_PAYMENT_ASSERT: expected 11 Billing tables after Payment application, got %',v_count; end if;
END $$;

SELECT 'BILLING_PAYMENT_APPLICATION_ASSERTIONS_PASS' AS result;
