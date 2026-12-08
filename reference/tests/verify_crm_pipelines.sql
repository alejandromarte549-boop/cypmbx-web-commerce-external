\set ON_ERROR_STOP on

-- ST-9-07 regression alignment: Communications message extensions are now legitimate phase scope.
DO $$
DECLARE v_missing int; v_rls int; v_browser_grants int; v_schema_browser_usage int; v_pipeline_tables int;
BEGIN
  SELECT count(*) INTO v_missing FROM (VALUES ('pipeline_definitions'),('pipeline_versions'),('pipeline_stages'),('stage_transitions')) AS expected(table_name)
   WHERE to_regclass('crm.'||expected.table_name) IS NULL;
  IF v_missing<>0 THEN RAISE EXCEPTION 'CRM_ST902_MISSING_TABLES: % expected pipeline tables are missing',v_missing; END IF;

  SELECT count(*) INTO v_pipeline_tables FROM information_schema.tables WHERE table_schema='crm' AND table_name IN ('pipeline_definitions','pipeline_versions','pipeline_stages','stage_transitions');
  IF v_pipeline_tables<>4 THEN RAISE EXCEPTION 'CRM_ST902_PIPELINE_TABLE_COUNT: expected 4, found %',v_pipeline_tables; END IF;

  SELECT count(*) INTO v_rls FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='crm' AND c.relname IN ('pipeline_definitions','pipeline_versions','pipeline_stages','stage_transitions') AND c.relkind='r' AND c.relrowsecurity;
  IF v_rls<>4 THEN RAISE EXCEPTION 'CRM_ST902_RLS_REQUIRED: expected 4/4 RLS tables, found %',v_rls; END IF;

  SELECT count(*) INTO v_browser_grants FROM information_schema.role_table_grants WHERE table_schema='crm' AND table_name IN ('pipeline_definitions','pipeline_versions','pipeline_stages','stage_transitions') AND grantee IN ('anon','authenticated');
  IF v_browser_grants<>0 THEN RAISE EXCEPTION 'CRM_ST902_BROWSER_TABLE_GRANTS: found % direct grants',v_browser_grants; END IF;

  SELECT count(*) INTO v_schema_browser_usage FROM information_schema.usage_privileges WHERE object_type='SCHEMA' AND object_name='crm' AND grantee IN ('anon','authenticated');
  IF v_schema_browser_usage<>0 THEN RAISE EXCEPTION 'CRM_ST902_BROWSER_SCHEMA_USAGE: found % schema grants',v_schema_browser_usage; END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname='crm' AND indexname='crm_pipeline_definitions_bu_code_uq')
     OR NOT EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname='crm' AND indexname='crm_pipeline_versions_current_published_uq') THEN RAISE EXCEPTION 'CRM_ST902_PIPELINE_UNIQUENESS_INDEX_MISSING'; END IF;

  IF (SELECT count(*) FROM pg_constraint con JOIN pg_class rel ON rel.oid=con.conrelid JOIN pg_namespace n ON n.oid=rel.relnamespace WHERE n.nspname='crm' AND rel.relname='stage_transitions' AND con.contype='f')<>3 THEN
    RAISE EXCEPTION 'CRM_ST902_TRANSITION_FKS_INVALID';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='crm' AND c.relname='pipeline_versions' AND t.tgname='crm_pipeline_versions_immutable_trg' AND NOT t.tgisinternal)
     OR NOT EXISTS (SELECT 1 FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='crm' AND c.relname='pipeline_stages' AND t.tgname='crm_pipeline_stages_immutable_trg' AND NOT t.tgisinternal)
     OR NOT EXISTS (SELECT 1 FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='crm' AND c.relname='stage_transitions' AND t.tgname='crm_stage_transitions_immutable_trg' AND NOT t.tgisinternal) THEN RAISE EXCEPTION 'CRM_ST902_IMMUTABILITY_TRIGGERS_MISSING'; END IF;
END $$;
SELECT 'CRM_PIPELINES_STRUCTURAL_PASS' AS result;
