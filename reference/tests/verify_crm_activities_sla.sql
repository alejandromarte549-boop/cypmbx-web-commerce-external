\set ON_ERROR_STOP on

DO $$
DECLARE v_missing int; v_rls int; v_browser_grants int; v_schema_browser_usage int; v_crm_tables int; v_app_api_mutate int;
BEGIN
  SELECT count(*) INTO v_missing FROM (VALUES ('activity_types'),('activities'),('notes'),('sla_policy_versions'),('opportunity_sla_state')) AS expected(table_name)
   WHERE to_regclass('crm.'||expected.table_name) IS NULL;
  IF v_missing<>0 THEN RAISE EXCEPTION 'CRM_ST905_MISSING_TABLES: % expected tables are missing',v_missing; END IF;

  SELECT count(*) INTO v_crm_tables FROM information_schema.tables WHERE table_schema='crm' AND table_type='BASE TABLE';
  IF v_crm_tables<>30 THEN RAISE EXCEPTION 'CRM_ST905_CRM_TABLE_COUNT: expected 30 after ST-9-06, found %',v_crm_tables; END IF;

  SELECT count(*) INTO v_rls FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='crm' AND c.relname IN ('activity_types','activities','notes','sla_policy_versions','opportunity_sla_state') AND c.relkind='r' AND c.relrowsecurity;
  IF v_rls<>5 THEN RAISE EXCEPTION 'CRM_ST905_RLS_REQUIRED: expected 5/5 tables, found %',v_rls; END IF;

  SELECT count(*) INTO v_browser_grants FROM information_schema.role_table_grants WHERE table_schema='crm' AND table_name IN ('activity_types','activities','notes','sla_policy_versions','opportunity_sla_state') AND grantee IN ('anon','authenticated');
  IF v_browser_grants<>0 THEN RAISE EXCEPTION 'CRM_ST905_BROWSER_TABLE_GRANTS: found % direct grants',v_browser_grants; END IF;

  SELECT count(*) INTO v_schema_browser_usage FROM information_schema.usage_privileges WHERE object_type='SCHEMA' AND object_name='crm' AND grantee IN ('anon','authenticated');
  IF v_schema_browser_usage<>0 THEN RAISE EXCEPTION 'CRM_ST905_BROWSER_SCHEMA_USAGE: found % schema grants',v_schema_browser_usage; END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname='crm' AND indexname='crm_activity_types_global_code_uq')
     OR NOT EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname='crm' AND indexname='crm_activity_types_bu_code_uq') THEN RAISE EXCEPTION 'CRM_ST905_ACTIVITY_TYPE_SCOPE_UNIQUENESS_MISSING'; END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='crm' AND c.relname='activities' AND t.tgname='crm_activities_no_delete_trg' AND NOT t.tgisinternal) THEN RAISE EXCEPTION 'CRM_ST905_ACTIVITY_DELETE_GUARD_MISSING'; END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='crm.notes'::regclass AND conname='crm_notes_subject_ck' AND contype='c') THEN RAISE EXCEPTION 'CRM_ST905_NOTE_SUBJECT_GUARD_MISSING'; END IF;

  IF (SELECT count(*) FROM pg_constraint WHERE conrelid='crm.sla_policy_versions'::regclass AND conname IN ('crm_sla_new_lead_alert_nonnegative_ck','crm_sla_new_lead_escalate_nonnegative_ck','crm_sla_inactive_alert_nonnegative_ck','crm_sla_inactive_escalate_nonnegative_ck','crm_sla_stage_stale_nonnegative_ck'))<>5 THEN RAISE EXCEPTION 'CRM_ST905_SLA_NONNEGATIVE_GUARDS_MISSING'; END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='crm.opportunity_sla_state'::regclass AND contype='f' AND pg_get_constraintdef(oid) ILIKE '%next_action_task_id%')
     OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='crm.opportunity_sla_state'::regclass AND contype='f' AND pg_get_constraintdef(oid) ILIKE '%policy_version_id%') THEN RAISE EXCEPTION 'CRM_ST905_SLA_PROJECTION_FKS_MISSING'; END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname='crm' AND indexname='crm_opportunity_sla_state_due_idx')
     OR NOT EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname='crm' AND indexname='crm_opportunity_sla_state_breach_idx') THEN RAISE EXCEPTION 'CRM_ST905_SLA_OPERATIONAL_INDEXES_MISSING'; END IF;

  SELECT count(*) INTO v_app_api_mutate FROM information_schema.role_table_grants WHERE table_schema='crm' AND table_name='opportunity_sla_state' AND grantee='app_api' AND privilege_type IN ('INSERT','UPDATE','DELETE','TRUNCATE');
  IF v_app_api_mutate<>0 THEN RAISE EXCEPTION 'CRM_ST905_SLA_PROJECTION_APP_API_MUTATION_ALLOWED'; END IF;

  IF NOT has_table_privilege('app_worker','crm.opportunity_sla_state','SELECT') OR NOT has_table_privilege('app_worker','crm.opportunity_sla_state','INSERT') OR NOT has_table_privilege('app_worker','crm.opportunity_sla_state','UPDATE') THEN RAISE EXCEPTION 'CRM_ST905_SLA_PROJECTION_WORKER_GRANTS_MISSING'; END IF;

  -- crm.opportunity_tags remains future scope; ST-9-07 Communications extensions are legitimate.
  IF to_regclass('crm.opportunity_tags') IS NOT NULL THEN RAISE EXCEPTION 'CRM_ST905_SCOPE_ADVANCED'; END IF;
END $$;
SELECT 'CRM_ACTIVITIES_SLA_STRUCTURAL_PASS' AS result;
