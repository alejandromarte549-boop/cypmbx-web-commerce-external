\set ON_ERROR_STOP on

BEGIN;

DO $$
DECLARE
  v_bu uuid;
  v_user uuid := extensions.gen_random_uuid();
  v_party uuid := extensions.gen_random_uuid();
  v_category uuid := extensions.gen_random_uuid();
  v_pipeline uuid;
  v_version uuid;
  v_stage uuid;
  v_other_pipeline uuid;
  v_other_version uuid;
  v_other_stage uuid;
  v_prospect uuid;
  v_opp1 uuid;
  v_opp2 uuid;
  v_history uuid;
  v_blocked boolean := false;
BEGIN
  SELECT id INTO v_bu
  FROM platform.business_units
  ORDER BY created_at NULLS LAST, id
  LIMIT 1;

  IF v_bu IS NULL THEN
    RAISE EXCEPTION 'CRM_ST903_TEST_FIXTURE_REQUIRES_BUSINESS_UNIT';
  END IF;

  INSERT INTO auth.users(id) VALUES (v_user);
  IF NOT EXISTS (SELECT 1 FROM iam.users WHERE id = v_user) THEN
    RAISE EXCEPTION 'CRM_ST903_IAM_PROVISIONING_FAILED';
  END IF;

  INSERT INTO customer.parties(id, party_type, display_name, status, created_by)
  VALUES (v_party, 'PERSON', 'ST903 Test Party', 'ACTIVE', v_user);

  INSERT INTO inventory.product_categories(
    id, business_unit_id, code, name, status, sort_order, created_by
  ) VALUES (
    v_category, v_bu, 'ST903-CAT', 'ST903 Category', 'ACTIVE', 0, v_user
  );

  INSERT INTO crm.pipeline_definitions(business_unit_id, code, name, created_by)
  VALUES (v_bu, 'ST903_MAIN', 'ST903 Main', v_user)
  RETURNING id INTO v_pipeline;

  INSERT INTO crm.pipeline_versions(
    pipeline_id, version_no, status, config_hash, created_by
  ) VALUES (
    v_pipeline, 1, 'DRAFT', 'st903-main-v1', v_user
  ) RETURNING id INTO v_version;

  INSERT INTO crm.pipeline_stages(
    pipeline_version_id, code, name, position, stage_kind
  ) VALUES (
    v_version, 'NEW', 'New', 1, 'ACTIVE'
  ) RETURNING id INTO v_stage;

  INSERT INTO crm.pipeline_definitions(business_unit_id, code, name, created_by)
  VALUES (v_bu, 'ST903_OTHER', 'ST903 Other', v_user)
  RETURNING id INTO v_other_pipeline;

  INSERT INTO crm.pipeline_versions(
    pipeline_id, version_no, status, config_hash, created_by
  ) VALUES (
    v_other_pipeline, 1, 'DRAFT', 'st903-other-v1', v_user
  ) RETURNING id INTO v_other_version;

  INSERT INTO crm.pipeline_stages(
    pipeline_version_id, code, name, position, stage_kind
  ) VALUES (
    v_other_version, 'OTHER_NEW', 'Other New', 1, 'ACTIVE'
  ) RETURNING id INTO v_other_stage;

  INSERT INTO crm.prospect_profiles(
    party_id, business_unit_id, status, first_seen_at
  ) VALUES (
    v_party, v_bu, 'PROSPECT', now()
  ) RETURNING id INTO v_prospect;

  v_blocked := false;
  BEGIN
    INSERT INTO crm.prospect_profiles(
      party_id, business_unit_id, status, first_seen_at
    ) VALUES (
      v_party, v_bu, 'PROSPECT', now()
    );
  EXCEPTION WHEN unique_violation THEN
    v_blocked := true;
  END;

  IF NOT v_blocked THEN
    RAISE EXCEPTION 'CRM_ST903_DUPLICATE_PROSPECT_PROFILE_ALLOWED';
  END IF;

  INSERT INTO crm.opportunities(
    opportunity_no, party_id, prospect_profile_id, business_unit_id,
    pipeline_version_id, current_stage_id, priority_code, created_by
  ) VALUES (
    'ST903-OPP-001', v_party, v_prospect, v_bu,
    v_version, v_stage, 'MEDIUM', v_user
  ) RETURNING id INTO v_opp1;

  -- T2H-005 baseline: the same Party may validly own a second opportunity.
  INSERT INTO crm.opportunities(
    opportunity_no, party_id, prospect_profile_id, business_unit_id,
    pipeline_version_id, current_stage_id, priority_code, created_by
  ) VALUES (
    'ST903-OPP-002', v_party, v_prospect, v_bu,
    v_version, v_stage, 'HIGH', v_user
  ) RETURNING id INTO v_opp2;

  IF (SELECT count(*) FROM crm.opportunities WHERE party_id = v_party) <> 2 THEN
    RAISE EXCEPTION 'CRM_ST903_SAME_PARTY_SECOND_OPPORTUNITY_FAILED';
  END IF;

  v_blocked := false;
  BEGIN
    INSERT INTO crm.opportunities(
      opportunity_no, party_id, prospect_profile_id, business_unit_id,
      pipeline_version_id, current_stage_id, priority_code, created_by
    ) VALUES (
      'ST903-OPP-CROSS', v_party, v_prospect, v_bu,
      v_version, v_other_stage, 'LOW', v_user
    );
  EXCEPTION WHEN foreign_key_violation THEN
    v_blocked := true;
  END;

  IF NOT v_blocked THEN
    RAISE EXCEPTION 'CRM_ST903_CROSS_VERSION_CURRENT_STAGE_ALLOWED';
  END IF;

  INSERT INTO crm.opportunity_stage_history(
    opportunity_id, from_stage_id, to_stage_id, pipeline_version_id,
    actor_user_id, source_type, occurred_at
  ) VALUES (
    v_opp1, null, v_stage, v_version,
    v_user, 'SYSTEM', now()
  ) RETURNING id INTO v_history;

  v_blocked := false;
  BEGIN
    UPDATE crm.opportunity_stage_history
       SET reason_text = 'tamper'
     WHERE id = v_history;
  EXCEPTION WHEN others THEN
    IF sqlerrm LIKE '%CRM_OPPORTUNITY_STAGE_HISTORY_APPEND_ONLY%' THEN
      v_blocked := true;
    ELSE
      RAISE;
    END IF;
  END;

  IF NOT v_blocked THEN
    RAISE EXCEPTION 'CRM_ST903_STAGE_HISTORY_MUTATION_ALLOWED';
  END IF;

  v_blocked := false;
  BEGIN
    INSERT INTO crm.opportunity_stage_history(
      opportunity_id, from_stage_id, to_stage_id, pipeline_version_id,
      actor_user_id, source_type, occurred_at
    ) VALUES (
      v_opp1, null, v_other_stage, v_other_version,
      v_user, 'SYSTEM', now()
    );
  EXCEPTION WHEN foreign_key_violation THEN
    v_blocked := true;
  END;

  IF NOT v_blocked THEN
    RAISE EXCEPTION 'CRM_ST903_HISTORY_CROSS_PIPELINE_ALLOWED';
  END IF;

  INSERT INTO crm.opportunity_interests(
    opportunity_id, category_id, interest_type, quantity, priority, notes
  ) VALUES (
    v_opp1, v_category, 'CONSULTED', 1, 1, 'fixture'
  );

  v_blocked := false;
  BEGIN
    INSERT INTO crm.opportunity_interests(
      opportunity_id, interest_type
    ) VALUES (
      v_opp1, 'CONSULTED'
    );
  EXCEPTION WHEN check_violation THEN
    v_blocked := true;
  END;

  IF NOT v_blocked THEN
    RAISE EXCEPTION 'CRM_ST903_INTEREST_WITHOUT_PRODUCT_OR_CATEGORY_ALLOWED';
  END IF;

  v_blocked := false;
  BEGIN
    INSERT INTO crm.opportunity_interests(
      opportunity_id, category_id, interest_type
    ) VALUES (
      v_opp2, v_category, 'INVALID'
    );
  EXCEPTION WHEN check_violation THEN
    v_blocked := true;
  END;

  IF NOT v_blocked THEN
    RAISE EXCEPTION 'CRM_ST903_INVALID_INTEREST_TYPE_ALLOWED';
  END IF;
END $$;

ROLLBACK;

SELECT 'CRM_PROSPECT_OPPORTUNITIES_BEHAVIOR_PASS' AS result;
