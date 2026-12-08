\set ON_ERROR_STOP on

DO $$
DECLARE v_count int;
BEGIN
  SELECT count(*) INTO v_count
  FROM information_schema.tables
  WHERE table_schema='sales' AND table_name IN ('layaway_contracts','layaway_schedule','external_financing_requests','fulfillments','fulfillment_lines');
  IF v_count<>5 THEN RAISE EXCEPTION 'Expected 5 Sales commercial-mode/fulfillment tables, got %',v_count; END IF;
END $$;

DO $$
DECLARE v_count int;
BEGIN
  SELECT count(*) INTO v_count
  FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
  WHERE n.nspname='sales' AND c.relname IN ('layaway_contracts','layaway_schedule','external_financing_requests','fulfillments','fulfillment_lines') AND c.relrowsecurity;
  IF v_count<>5 THEN RAISE EXCEPTION 'Expected RLS on all 5 Sales commercial-mode/fulfillment tables, got %',v_count; END IF;
END $$;

DO $$
DECLARE v_count int;
BEGIN
  SELECT count(*) INTO v_count FROM iam.permissions
  WHERE status='ACTIVE' AND code IN ('SALES.LAYAWAY.READ','SALES.LAYAWAY.MANAGE','SALES.FINANCING.READ','SALES.FINANCING.MANAGE','SALES.FULFILLMENT.READ','SALES.FULFILLMENT.MANAGE','SALES.FULFILLMENT.DISPATCH');
  IF v_count<>7 THEN RAISE EXCEPTION 'Expected 7 Sales mode/fulfillment permissions, got %',v_count; END IF;
  SELECT count(*) INTO v_count
  FROM iam.role_permissions rp JOIN iam.permissions p ON p.id=rp.permission_id
  WHERE rp.role_id='40000000-0000-0000-0000-000000000001' AND rp.status='ACTIVE'
    AND p.code IN ('SALES.LAYAWAY.READ','SALES.LAYAWAY.MANAGE','SALES.FINANCING.READ','SALES.FINANCING.MANAGE','SALES.FULFILLMENT.READ','SALES.FULFILLMENT.MANAGE','SALES.FULFILLMENT.DISPATCH');
  IF v_count<>7 THEN RAISE EXCEPTION 'Expected 7 Super Admin Sales mode/fulfillment links, got %',v_count; END IF;
END $$;

DO $$
DECLARE v_missing text;
BEGIN
  SELECT string_agg(x.sig,', ') INTO v_missing
  FROM (values
    ('sales.create_layaway_contract(uuid,text,numeric,numeric,integer,numeric,integer,text)'),
    ('sales.record_layaway_schedule(uuid,jsonb)'),
    ('sales.activate_layaway_contract(uuid)'),
    ('sales.cancel_layaway_contract(uuid,text)'),
    ('sales.complete_layaway_contract(uuid)'),
    ('sales.submit_external_financing_request(uuid,uuid,numeric,text,text)'),
    ('sales.mark_external_financing_pending(uuid,text,text)'),
    ('sales.record_external_financing_decision(uuid,text,text,numeric,text,text)'),
    ('sales.cancel_external_financing_request(uuid,text)'),
    ('sales.confirm_order(uuid)'),
    ('inventory.consume_reservation_for_fulfillment(uuid,uuid,jsonb,text)'),
    ('sales.request_fulfillment(uuid,text,text,uuid,jsonb,text)'),
    ('sales.reserve_fulfillment(uuid)'),
    ('sales.mark_fulfillment_ready(uuid)'),
    ('sales.dispatch_fulfillment(uuid,text)'),
    ('sales.complete_fulfillment(uuid,text)'),
    ('sales.cancel_fulfillment(uuid,text)')
  ) x(sig)
  WHERE to_regprocedure(x.sig) IS NULL;
  IF v_missing IS NOT NULL THEN RAISE EXCEPTION 'Missing command functions: %',v_missing; END IF;
END $$;

DO $$
DECLARE v_count int;
BEGIN
  SELECT count(*) INTO v_count
  FROM information_schema.role_table_grants
  WHERE table_schema='sales' AND table_name IN ('layaway_contracts','layaway_schedule','external_financing_requests','fulfillments','fulfillment_lines')
    AND grantee IN ('anon','authenticated');
  IF v_count<>0 THEN RAISE EXCEPTION 'Browser direct table grants detected: %',v_count; END IF;
END $$;

DO $$
DECLARE v_count int;
BEGIN
  SELECT count(*) INTO v_count
  FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  JOIN aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a ON true
  JOIN pg_roles r ON r.oid=a.grantee
  WHERE n.nspname IN ('sales','inventory')
    AND p.proname IN ('create_layaway_contract','record_layaway_schedule','activate_layaway_contract','cancel_layaway_contract','complete_layaway_contract','submit_external_financing_request','mark_external_financing_pending','record_external_financing_decision','cancel_external_financing_request','request_fulfillment','reserve_fulfillment','mark_fulfillment_ready','dispatch_fulfillment','complete_fulfillment','cancel_fulfillment','consume_reservation_for_fulfillment')
    AND r.rolname IN ('anon','authenticated') AND a.privilege_type='EXECUTE';
  IF v_count<>0 THEN RAISE EXCEPTION 'Browser execute grants detected on command surface: %',v_count; END IF;
END $$;

DO $$
BEGIN
  IF to_regprocedure('api.my_sales_commercial_modes(uuid,text,integer)') IS NULL THEN RAISE EXCEPTION 'Missing api.my_sales_commercial_modes'; END IF;
  IF to_regprocedure('api.my_sales_fulfillments(uuid,text,integer)') IS NULL THEN RAISE EXCEPTION 'Missing api.my_sales_fulfillments'; END IF;
  IF has_function_privilege('anon','api.my_sales_commercial_modes(uuid,text,integer)','EXECUTE') THEN RAISE EXCEPTION 'anon can execute api.my_sales_commercial_modes'; END IF;
  IF has_function_privilege('anon','api.my_sales_fulfillments(uuid,text,integer)','EXECUTE') THEN RAISE EXCEPTION 'anon can execute api.my_sales_fulfillments'; END IF;
  IF NOT has_function_privilege('authenticated','api.my_sales_commercial_modes(uuid,text,integer)','EXECUTE') THEN RAISE EXCEPTION 'authenticated cannot execute api.my_sales_commercial_modes'; END IF;
  IF NOT has_function_privilege('authenticated','api.my_sales_fulfillments(uuid,text,integer)','EXECUTE') THEN RAISE EXCEPTION 'authenticated cannot execute api.my_sales_fulfillments'; END IF;
END $$;

DO $$
DECLARE v_count int;
BEGIN
  SELECT count(*) INTO v_count FROM pg_constraint
  WHERE conname IN ('sales_orders_layaway_contract_fk','sales_orders_external_financing_request_fk');
  IF v_count<>2 THEN RAISE EXCEPTION 'Sales Order commercial-mode FKs missing'; END IF;
END $$;

SELECT 'SALES_COMMERCIAL_MODES_FULFILLMENT_ASSERTIONS_PASS' AS result;
