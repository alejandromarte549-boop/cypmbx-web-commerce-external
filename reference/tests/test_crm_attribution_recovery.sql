\set ON_ERROR_STOP on

BEGIN;
DO $$
DECLARE
  v_bu uuid;
  v_user uuid := extensions.gen_random_uuid();
  v_party uuid := extensions.gen_random_uuid();
  v_pipeline uuid;
  v_version uuid;
  v_stage uuid;
  v_prospect uuid;
  v_opp uuid;
  v_recovered_opp uuid;
  v_source uuid;
  v_campaign uuid;
  v_touch uuid;
  v_loss uuid;
  v_closure1 uuid;
  v_closure2 uuid;
  v_recovery uuid;
  v_attempt uuid;
  v_blocked boolean;
BEGIN
  SELECT id INTO v_bu FROM platform.business_units ORDER BY created_at NULLS LAST,id LIMIT 1;
  IF v_bu IS NULL THEN RAISE EXCEPTION 'CRM_ST906_TEST_FIXTURE_REQUIRES_BUSINESS_UNIT'; END IF;

  INSERT INTO auth.users(id) VALUES (v_user);
  INSERT INTO customer.parties(id,party_type,display_name,status,created_by)
    VALUES (v_party,'PERSON','ST906 Party','ACTIVE',v_user);

  INSERT INTO crm.pipeline_definitions(business_unit_id,code,name,created_by)
    VALUES (v_bu,'ST906_MAIN','ST906 Main',v_user) RETURNING id INTO v_pipeline;
  INSERT INTO crm.pipeline_versions(pipeline_id,version_no,status,config_hash,created_by)
    VALUES (v_pipeline,1,'DRAFT','st906-v1',v_user) RETURNING id INTO v_version;
  INSERT INTO crm.pipeline_stages(pipeline_version_id,code,name,position,stage_kind)
    VALUES (v_version,'LOST','Lost',1,'LOST') RETURNING id INTO v_stage;
  INSERT INTO crm.prospect_profiles(party_id,business_unit_id,first_seen_at)
    VALUES (v_party,v_bu,now()) RETURNING id INTO v_prospect;
  INSERT INTO crm.opportunities(opportunity_no,party_id,prospect_profile_id,business_unit_id,pipeline_version_id,current_stage_id,created_by)
    VALUES ('ST906-OPP-001',v_party,v_prospect,v_bu,v_version,v_stage,v_user) RETURNING id INTO v_opp;
  INSERT INTO crm.opportunities(opportunity_no,party_id,prospect_profile_id,business_unit_id,pipeline_version_id,current_stage_id,created_by)
    VALUES ('ST906-OPP-002',v_party,v_prospect,v_bu,v_version,v_stage,v_user) RETURNING id INTO v_recovered_opp;

  INSERT INTO crm.sources(business_unit_id,code,name,platform_code)
    VALUES (v_bu,'ST906_SRC','ST906 Source','TEST') RETURNING id INTO v_source;
  INSERT INTO crm.campaigns(business_unit_id,source_id,code,name)
    VALUES (v_bu,v_source,'ST906_CAMP','ST906 Campaign') RETURNING id INTO v_campaign;

  UPDATE crm.prospect_profiles SET first_campaign_id=v_campaign WHERE id=v_prospect;
  IF (SELECT first_campaign_id FROM crm.prospect_profiles WHERE id=v_prospect)<>v_campaign THEN
    RAISE EXCEPTION 'CRM_ST906_FIRST_CAMPAIGN_FK_NOT_PERSISTED';
  END IF;

  -- T2H-025 baseline: attribution is valid without provider campaign/ad metadata; nothing is fabricated.
  INSERT INTO crm.attribution_touches(party_id,opportunity_id,source_id,provider_metadata,is_manual,captured_by,occurred_at)
    VALUES (v_party,v_opp,v_source,'{}'::jsonb,false,v_user,now()) RETURNING id INTO v_touch;
  IF EXISTS (
    SELECT 1 FROM crm.attribution_touches
    WHERE id=v_touch AND (campaign_id IS NOT NULL OR external_adset_id IS NOT NULL OR external_ad_id IS NOT NULL OR external_reference IS NOT NULL)
  ) THEN RAISE EXCEPTION 'CRM_ST906_ATTRIBUTION_METADATA_FABRICATED'; END IF;

  v_blocked:=false;
  BEGIN DELETE FROM crm.attribution_touches WHERE id=v_touch;
  EXCEPTION WHEN raise_exception THEN v_blocked:=true; END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'CRM_ST906_ATTRIBUTION_HISTORY_DELETE_ALLOWED'; END IF;

  INSERT INTO crm.future_needs(party_id,source_opportunity_id,horizon_code,status,created_by)
    VALUES (v_party,v_opp,'FUTURE','OPEN',v_user);
  IF NOT EXISTS (SELECT 1 FROM crm.future_needs WHERE party_id=v_party AND source_opportunity_id=v_opp) THEN
    RAISE EXCEPTION 'CRM_ST906_FUTURE_NEED_NOT_PERSISTED';
  END IF;

  INSERT INTO crm.post_sale_policies(business_unit_id,version_no,status,steps_json)
    VALUES (v_bu,1,'DRAFT','[]'::jsonb);
  IF (SELECT steps_json FROM crm.post_sale_policies WHERE business_unit_id=v_bu AND version_no=1) <> '[]'::jsonb THEN
    RAISE EXCEPTION 'CRM_ST906_POST_SALE_TIMINGS_INVENTED';
  END IF;

  INSERT INTO crm.loss_reasons(business_unit_id,code,name)
    VALUES (v_bu,'ST906_LOSS','ST906 Loss') RETURNING id INTO v_loss;

  v_blocked:=false;
  BEGIN
    INSERT INTO crm.opportunity_closures(opportunity_id,closure_type,closed_by,closed_at)
      VALUES (v_opp,'LOST',v_user,now());
  EXCEPTION WHEN check_violation THEN v_blocked:=true; END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'CRM_ST906_LOST_WITHOUT_REASON_ALLOWED'; END IF;

  INSERT INTO crm.opportunity_closures(opportunity_id,closure_type,loss_reason_id,closed_by,closed_at)
    VALUES (v_opp,'LOST',v_loss,v_user,now()) RETURNING id INTO v_closure1;
  INSERT INTO crm.opportunity_closures(opportunity_id,closure_type,loss_reason_id,closed_by,closed_at)
    VALUES (v_opp,'LOST',v_loss,v_user,now()+interval '1 second') RETURNING id INTO v_closure2;
  UPDATE crm.opportunity_closures SET superseded_by_closure_id=v_closure2 WHERE id=v_closure1;
  IF (SELECT superseded_by_closure_id FROM crm.opportunity_closures WHERE id=v_closure1)<>v_closure2 THEN
    RAISE EXCEPTION 'CRM_ST906_CLOSURE_SUPERSESSION_NOT_PRESERVED';
  END IF;

  v_blocked:=false;
  BEGIN UPDATE crm.opportunity_closures SET explanation='rewrite' WHERE id=v_closure1;
  EXCEPTION WHEN raise_exception THEN v_blocked:=true; END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'CRM_ST906_CLOSURE_HISTORY_REWRITE_ALLOWED'; END IF;

  INSERT INTO crm.recovery_cases(party_id,original_opportunity_id,source_closure_id,status,opened_at,recovered_opportunity_id)
    VALUES (v_party,v_opp,v_closure2,'OPEN',now(),v_recovered_opp) RETURNING id INTO v_recovery;
  IF NOT EXISTS (
    SELECT 1 FROM crm.recovery_cases
    WHERE id=v_recovery AND original_opportunity_id=v_opp AND recovered_opportunity_id=v_recovered_opp
  ) THEN RAISE EXCEPTION 'CRM_ST906_RECOVERY_ORIGINAL_LINK_NOT_PRESERVED'; END IF;

  INSERT INTO crm.recovery_attempts(recovery_case_id,actor_user_id,channel_code,result_code,attempted_at)
    VALUES (v_recovery,v_user,'PHONE','CONTACTED',now()) RETURNING id INTO v_attempt;
  v_blocked:=false;
  BEGIN UPDATE crm.recovery_attempts SET result_code='REWRITTEN' WHERE id=v_attempt;
  EXCEPTION WHEN raise_exception THEN v_blocked:=true; END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'CRM_ST906_RECOVERY_ATTEMPT_REWRITE_ALLOWED'; END IF;
END $$;
ROLLBACK;
SELECT 'CRM_ATTRIBUTION_RECOVERY_BEHAVIOR_PASS' AS result;
