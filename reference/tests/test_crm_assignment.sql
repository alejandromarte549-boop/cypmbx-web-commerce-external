\set ON_ERROR_STOP on

BEGIN;

DO $$
DECLARE
  v_bu uuid;
  v_user1 uuid := extensions.gen_random_uuid();
  v_user2 uuid := extensions.gen_random_uuid();
  v_party_customer uuid := extensions.gen_random_uuid();
  v_party_seller1 uuid := extensions.gen_random_uuid();
  v_party_seller2 uuid := extensions.gen_random_uuid();
  v_employee1 uuid;
  v_employee2 uuid;
  v_seller1 uuid;
  v_seller2 uuid;
  v_pipeline uuid;
  v_version uuid;
  v_stage uuid;
  v_prospect uuid;
  v_opp uuid;
  v_pool uuid;
  v_policy uuid;
  v_run uuid;
  v_assignment1 uuid;
  v_assignment2 uuid;
  v_blocked boolean := false;
BEGIN
  SELECT id INTO v_bu
  FROM platform.business_units
  ORDER BY created_at NULLS LAST, id
  LIMIT 1;

  IF v_bu IS NULL THEN
    RAISE EXCEPTION 'CRM_ST904_TEST_FIXTURE_REQUIRES_BUSINESS_UNIT';
  END IF;

  INSERT INTO auth.users(id) VALUES (v_user1), (v_user2);

  INSERT INTO customer.parties(id, party_type, display_name, status, created_by)
  VALUES
    (v_party_customer, 'PERSON', 'ST904 Customer', 'ACTIVE', v_user1),
    (v_party_seller1, 'PERSON', 'ST904 Seller One', 'ACTIVE', v_user1),
    (v_party_seller2, 'PERSON', 'ST904 Seller Two', 'ACTIVE', v_user1);

  INSERT INTO people.employees(person_party_id, employee_code, status)
  VALUES (v_party_seller1, 'ST904-E1', 'ACTIVE')
  RETURNING id INTO v_employee1;

  INSERT INTO people.employees(person_party_id, employee_code, status)
  VALUES (v_party_seller2, 'ST904-E2', 'ACTIVE')
  RETURNING id INTO v_employee2;

  INSERT INTO commercial.seller_profiles(
    employee_id, user_id, business_unit_id, seller_code, status, created_by
  ) VALUES (
    v_employee1, v_user1, v_bu, 'ST904-S1', 'ACTIVE', v_user1
  ) RETURNING id INTO v_seller1;

  INSERT INTO commercial.seller_profiles(
    employee_id, user_id, business_unit_id, seller_code, status, created_by
  ) VALUES (
    v_employee2, v_user2, v_bu, 'ST904-S2', 'ACTIVE', v_user1
  ) RETURNING id INTO v_seller2;

  INSERT INTO crm.pipeline_definitions(business_unit_id, code, name, created_by)
  VALUES (v_bu, 'ST904_MAIN', 'ST904 Main', v_user1)
  RETURNING id INTO v_pipeline;

  INSERT INTO crm.pipeline_versions(
    pipeline_id, version_no, status, config_hash, created_by
  ) VALUES (
    v_pipeline, 1, 'DRAFT', 'st904-main-v1', v_user1
  ) RETURNING id INTO v_version;

  INSERT INTO crm.pipeline_stages(
    pipeline_version_id, code, name, position, stage_kind
  ) VALUES (
    v_version, 'NEW', 'New', 1, 'ACTIVE'
  ) RETURNING id INTO v_stage;

  INSERT INTO crm.prospect_profiles(party_id, business_unit_id, first_seen_at)
  VALUES (v_party_customer, v_bu, now())
  RETURNING id INTO v_prospect;

  INSERT INTO crm.opportunities(
    opportunity_no, party_id, prospect_profile_id, business_unit_id,
    pipeline_version_id, current_stage_id, created_by
  ) VALUES (
    'ST904-OPP-001', v_party_customer, v_prospect, v_bu,
    v_version, v_stage, v_user1
  ) RETURNING id INTO v_opp;

  INSERT INTO crm.assignment_pools(business_unit_id, code, name)
  VALUES (v_bu, 'ST904-POOL', 'ST904 Pool')
  RETURNING id INTO v_pool;

  INSERT INTO crm.assignment_pool_members(
    pool_id, seller_profile_id, weight, valid_from
  ) VALUES
    (v_pool, v_seller1, 1, now()),
    (v_pool, v_seller2, 1, now());

  INSERT INTO crm.assignment_policy_versions(
    pool_id, version_no, status, valid_from
  ) VALUES (
    v_pool, 1, 'PUBLISHED', now()
  ) RETURNING id INTO v_policy;

  IF NOT (SELECT use_seller_affinity FROM crm.assignment_policy_versions WHERE id=v_policy) THEN
    RAISE EXCEPTION 'CRM_ST904_AFFINITY_DEFAULT_NOT_ENABLED';
  END IF;

  INSERT INTO crm.party_seller_affinities(
    party_id, business_unit_id, seller_profile_id, source_type,
    strength, valid_from, last_success_at
  ) VALUES (
    v_party_customer, v_bu, v_seller1, 'PRIOR_SUCCESS',
    90, now(), now()
  );

  INSERT INTO crm.assignment_runs(
    opportunity_id, pool_id, policy_version_id, trigger_code,
    idempotency_key, status, started_at
  ) VALUES (
    v_opp, v_pool, v_policy, 'OPPORTUNITY_CREATED',
    'st904-run-001', 'STARTED', now()
  ) RETURNING id INTO v_run;

  INSERT INTO crm.assignment_run_candidates(
    assignment_run_id, seller_profile_id, candidate_order, eligible,
    active_workload, affinity_score, availability_snapshot, selected
  ) VALUES
    (v_run, v_seller1, 1, true, 0, 90, '{"available":true}'::jsonb, true),
    (v_run, v_seller2, 2, true, 0, null, '{"available":true}'::jsonb, false);

  IF (SELECT count(*) FROM crm.assignment_run_candidates WHERE assignment_run_id=v_run) <> 2 THEN
    RAISE EXCEPTION 'CRM_ST904_RUN_DID_NOT_PRESERVE_ALL_CANDIDATES';
  END IF;

  v_blocked := false;
  BEGIN
    INSERT INTO crm.assignment_runs(
      opportunity_id, pool_id, policy_version_id, trigger_code,
      idempotency_key, status, started_at
    ) VALUES (
      v_opp, v_pool, v_policy, 'OPPORTUNITY_CREATED',
      'st904-run-001', 'STARTED', now()
    );
  EXCEPTION WHEN unique_violation THEN
    v_blocked := true;
  END;

  IF NOT v_blocked THEN
    RAISE EXCEPTION 'CRM_ST904_DUPLICATE_RUN_IDEMPOTENCY_ALLOWED';
  END IF;

  INSERT INTO crm.opportunity_assignments(
    opportunity_id, seller_profile_id, assignment_run_id,
    assignment_type, reason_code, started_at
  ) VALUES (
    v_opp, v_seller1, v_run,
    'AFFINITY', 'RETURNING_PARTY', now()
  ) RETURNING id INTO v_assignment1;

  UPDATE crm.opportunities
     SET current_assignment_id = v_assignment1,
         assigned_seller_id = v_seller1
   WHERE id = v_opp;

  v_blocked := false;
  BEGIN
    INSERT INTO crm.opportunity_assignments(
      opportunity_id, seller_profile_id, assignment_type, started_at
    ) VALUES (
      v_opp, v_seller2, 'ROUND_ROBIN', now()
    );
  EXCEPTION WHEN unique_violation THEN
    v_blocked := true;
  END;

  IF NOT v_blocked THEN
    RAISE EXCEPTION 'CRM_ST904_CONCURRENT_ACTIVE_ASSIGNMENT_ALLOWED';
  END IF;

  UPDATE crm.opportunity_assignments
     SET ended_at = now(), ended_by_user_id = v_user1
   WHERE id = v_assignment1;

  INSERT INTO crm.opportunity_assignments(
    opportunity_id, seller_profile_id, assigned_by_user_id,
    assignment_type, reason_code, reason_text, started_at
  ) VALUES (
    v_opp, v_seller2, v_user1,
    'LEADER_OVERRIDE', 'LEADER_REALLOCATE', 'ST904 authorized reassignment', now()
  ) RETURNING id INTO v_assignment2;

  UPDATE crm.opportunities
     SET current_assignment_id = v_assignment2,
         assigned_seller_id = v_seller2
   WHERE id = v_opp;

  IF (SELECT count(*) FROM crm.opportunity_assignments WHERE opportunity_id=v_opp) <> 2 THEN
    RAISE EXCEPTION 'CRM_ST904_REASSIGNMENT_HISTORY_NOT_PRESERVED';
  END IF;

  IF (SELECT reason_text FROM crm.opportunity_assignments WHERE id=v_assignment2) <> 'ST904 authorized reassignment' THEN
    RAISE EXCEPTION 'CRM_ST904_REASSIGNMENT_REASON_NOT_PRESERVED';
  END IF;

  v_blocked := false;
  BEGIN
    UPDATE crm.opportunities
       SET current_assignment_id = extensions.gen_random_uuid()
     WHERE id = v_opp;
  EXCEPTION WHEN foreign_key_violation THEN
    v_blocked := true;
  END;

  IF NOT v_blocked THEN
    RAISE EXCEPTION 'CRM_ST904_INVALID_CURRENT_ASSIGNMENT_ALLOWED';
  END IF;

  v_blocked := false;
  BEGIN
    INSERT INTO crm.opportunity_assignments(
      opportunity_id, seller_profile_id, assignment_type, started_at
    ) VALUES (
      v_opp, v_seller1, 'INVALID', now()
    );
  EXCEPTION WHEN check_violation THEN
    v_blocked := true;
  END;

  IF NOT v_blocked THEN
    RAISE EXCEPTION 'CRM_ST904_INVALID_ASSIGNMENT_TYPE_ALLOWED';
  END IF;

  v_blocked := false;
  BEGIN
    INSERT INTO crm.assignment_runs(
      opportunity_id, pool_id, policy_version_id, trigger_code,
      idempotency_key, status, started_at
    ) VALUES (
      v_opp, v_pool, v_policy, 'MANUAL',
      'st904-run-invalid-status', 'INVALID', now()
    );
  EXCEPTION WHEN check_violation THEN
    v_blocked := true;
  END;

  IF NOT v_blocked THEN
    RAISE EXCEPTION 'CRM_ST904_INVALID_RUN_STATUS_ALLOWED';
  END IF;
END $$;

ROLLBACK;

SELECT 'CRM_ASSIGNMENT_BEHAVIOR_PASS' AS result;
