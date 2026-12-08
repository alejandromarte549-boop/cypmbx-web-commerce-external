\set ON_ERROR_STOP on

DO $$
DECLARE v_missing int; v_rls int; v_browser_grants int; v_schema_browser_usage int; v_crm_tables int; v_assignment_fk int; v_campaign_fk int;
BEGIN
  SELECT count(*) INTO v_missing FROM (VALUES ('prospect_profiles'),('opportunities'),('opportunity_stage_history'),('opportunity_interests')) AS expected(table_name)
   WHERE to_regclass('crm.'||expected.table_name) IS NULL;
  IF v_missing<>0 THEN RAISE EXCEPTION 'CRM_ST903_MISSING_TABLES: % expected tables are missing',v_missing; END IF;

  SELECT count(*) INTO v_crm_tables FROM information_schema.tables WHERE table_schema='crm' AND table_type='BASE TABLE';
  IF v_crm_tables<>30 THEN RAISE EXCEPTION 'CRM_ST903_CRM_TABLE_COUNT: expected 30 after ST-9-06, found %',v_crm_tables; END IF;

  SELECT count(*) INTO v_rls FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='crm' AND c.relname IN ('prospect_profiles','opportunities','opportunity_stage_history','opportunity_interests') AND c.relkind='r' AND c.relrowsecurity;
  IF v_rls<>4 THEN RAISE EXCEPTION 'CRM_ST903_RLS_REQUIRED: expected 4/4 opportunity tables, found %',v_rls; END IF;

  SELECT count(*) INTO v_browser_grants FROM information_schema.role_table_grants WHERE table_schema='crm' AND table_name IN ('prospect_profiles','opportunities','opportunity_stage_history','opportunity_interests') AND grantee IN ('anon','authenticated');
  IF v_browser_grants<>0 THEN RAISE EXCEPTION 'CRM_ST903_BROWSER_TABLE_GRANTS: found % direct grants',v_browser_grants; END IF;

  SELECT count(*) INTO v_schema_browser_usage FROM information_schema.usage_privileges WHERE object_type='SCHEMA' AND object_name='crm' AND grantee IN ('anon','authenticated');
  IF v_schema_browser_usage<>0 THEN RAISE EXCEPTION 'CRM_ST903_BROWSER_SCHEMA_USAGE: found % schema grants',v_schema_browser_usage; END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='crm_prospect_profiles_party_bu_uq' AND conrelid='crm.prospect_profiles'::regclass) THEN RAISE EXCEPTION 'CRM_ST903_PROSPECT_PARTY_BU_UNIQUENESS_MISSING'; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='crm_opportunities_pipeline_stage_fk' AND conrelid='crm.opportunities'::regclass AND contype='f') THEN RAISE EXCEPTION 'CRM_ST903_OPPORTUNITY_STAGE_VERSION_GUARD_MISSING'; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='crm_opportunity_stage_history_opportunity_pipeline_fk' AND conrelid='crm.opportunity_stage_history'::regclass AND contype='f')
     OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='crm_opportunity_stage_history_from_stage_fk' AND conrelid='crm.opportunity_stage_history'::regclass AND contype='f')
     OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='crm_opportunity_stage_history_to_stage_fk' AND conrelid='crm.opportunity_stage_history'::regclass AND contype='f') THEN RAISE EXCEPTION 'CRM_ST903_STAGE_HISTORY_VERSION_GUARDS_MISSING'; END IF;

  SELECT count(*) INTO v_assignment_fk FROM pg_constraint con JOIN pg_class rel ON rel.oid=con.conrelid JOIN pg_namespace n ON n.oid=rel.relnamespace WHERE n.nspname='crm' AND rel.relname='opportunities' AND con.contype='f' AND pg_get_constraintdef(con.oid) ILIKE '%current_assignment_id%';
  IF v_assignment_fk<>1 THEN RAISE EXCEPTION 'CRM_ST903_ASSIGNMENT_FK_EXPECTED_AFTER_ST904: expected 1, found %',v_assignment_fk; END IF;

  SELECT count(*) INTO v_campaign_fk FROM pg_constraint con JOIN pg_class rel ON rel.oid=con.conrelid JOIN pg_namespace n ON n.oid=rel.relnamespace WHERE n.nspname='crm' AND rel.relname='prospect_profiles' AND con.contype='f' AND con.conname='crm_prospect_profiles_first_campaign_fk';
  IF v_campaign_fk<>1 THEN RAISE EXCEPTION 'CRM_ST903_CAMPAIGN_FK_EXPECTED_AFTER_ST906: expected 1, found %',v_campaign_fk; END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='crm' AND c.relname='opportunity_stage_history' AND t.tgname='crm_opportunity_stage_history_append_only_trg' AND NOT t.tgisinternal) THEN RAISE EXCEPTION 'CRM_ST903_STAGE_HISTORY_APPEND_ONLY_TRIGGER_MISSING'; END IF;
END $$;
SELECT 'CRM_PROSPECT_OPPORTUNITIES_STRUCTURAL_PASS' AS result;
