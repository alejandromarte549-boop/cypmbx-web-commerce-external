\set ON_ERROR_STOP on

DO $$
DECLARE v_missing int; v_rls int; v_browser_grants int; v_schema_browser_usage int; v_crm_tables int;
BEGIN
  SELECT count(*) INTO v_missing FROM (VALUES ('assignment_pools'),('assignment_pool_members'),('assignment_policy_versions'),('assignment_runs'),('assignment_run_candidates'),('opportunity_assignments'),('party_seller_affinities')) AS expected(table_name)
   WHERE to_regclass('crm.'||expected.table_name) IS NULL;
  IF v_missing<>0 THEN RAISE EXCEPTION 'CRM_ST904_MISSING_TABLES: % expected tables are missing',v_missing; END IF;

  SELECT count(*) INTO v_crm_tables FROM information_schema.tables WHERE table_schema='crm' AND table_type='BASE TABLE';
  IF v_crm_tables<>30 THEN RAISE EXCEPTION 'CRM_ST904_CRM_TABLE_COUNT: expected 30 after ST-9-06, found %',v_crm_tables; END IF;

  SELECT count(*) INTO v_rls FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='crm' AND c.relname IN ('assignment_pools','assignment_pool_members','assignment_policy_versions','assignment_runs','assignment_run_candidates','opportunity_assignments','party_seller_affinities') AND c.relkind='r' AND c.relrowsecurity;
  IF v_rls<>7 THEN RAISE EXCEPTION 'CRM_ST904_RLS_REQUIRED: expected 7/7 new tables, found %',v_rls; END IF;

  SELECT count(*) INTO v_browser_grants FROM information_schema.role_table_grants WHERE table_schema='crm' AND table_name IN ('assignment_pools','assignment_pool_members','assignment_policy_versions','assignment_runs','assignment_run_candidates','opportunity_assignments','party_seller_affinities') AND grantee IN ('anon','authenticated');
  IF v_browser_grants<>0 THEN RAISE EXCEPTION 'CRM_ST904_BROWSER_TABLE_GRANTS: found % direct grants',v_browser_grants; END IF;

  SELECT count(*) INTO v_schema_browser_usage FROM information_schema.usage_privileges WHERE object_type='SCHEMA' AND object_name='crm' AND grantee IN ('anon','authenticated');
  IF v_schema_browser_usage<>0 THEN RAISE EXCEPTION 'CRM_ST904_BROWSER_SCHEMA_USAGE: found % schema grants',v_schema_browser_usage; END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname='crm' AND indexname='crm_opportunity_assignments_one_active_uq') THEN RAISE EXCEPTION 'CRM_ST904_ONE_ACTIVE_ASSIGNMENT_INDEX_MISSING'; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='crm.opportunities'::regclass AND conname='crm_opportunities_current_assignment_fk' AND contype='f') THEN RAISE EXCEPTION 'CRM_ST904_CURRENT_ASSIGNMENT_FK_MISSING'; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='crm.assignment_runs'::regclass AND conname='assignment_runs_idempotency_key_key' AND contype='u') THEN RAISE EXCEPTION 'CRM_ST904_RUN_IDEMPOTENCY_UNIQUENESS_MISSING'; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='crm.assignment_run_candidates'::regclass AND conname='crm_assignment_run_candidates_uq' AND contype='u') THEN RAISE EXCEPTION 'CRM_ST904_RUN_CANDIDATE_UNIQUENESS_MISSING'; END IF;
END $$;
SELECT 'CRM_ASSIGNMENT_STRUCTURAL_PASS' AS result;
