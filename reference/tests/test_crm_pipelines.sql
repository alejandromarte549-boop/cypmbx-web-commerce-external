\set ON_ERROR_STOP on

BEGIN;

DO $$
DECLARE
  v_bu uuid;
  v_user uuid := extensions.gen_random_uuid();
  v_pipeline uuid;
  v_pipeline_2 uuid;
  v_v1 uuid;
  v_v2 uuid;
  v_other_version uuid;
  v_new uuid;
  v_won uuid;
  v_other_stage uuid;
  v_blocked boolean := false;
BEGIN
  SELECT id INTO v_bu
  FROM platform.business_units
  ORDER BY created_at NULLS LAST, id
  LIMIT 1;

  IF v_bu IS NULL THEN
    RAISE EXCEPTION 'CRM_ST902_TEST_FIXTURE_REQUIRES_BUSINESS_UNIT';
  END IF;

  -- Local/CI-only actor fixture. Foundation provisions iam.users from
  -- auth.users; exercise that canonical path and roll everything back.
  INSERT INTO auth.users(id)
  VALUES (v_user);

  IF NOT EXISTS (SELECT 1 FROM iam.users WHERE id = v_user) THEN
    RAISE EXCEPTION 'CRM_ST902_IAM_PROVISIONING_FAILED';
  END IF;

  INSERT INTO crm.pipeline_definitions(business_unit_id, code, name, created_by)
  VALUES (v_bu, 'ST902_MAIN', 'ST902 Main', v_user)
  RETURNING id INTO v_pipeline;

  BEGIN
    INSERT INTO crm.pipeline_definitions(business_unit_id, code, name, created_by)
    VALUES (v_bu, 'st902_main', 'duplicate', v_user);
  EXCEPTION WHEN unique_violation THEN
    v_blocked := true;
  END;

  IF NOT v_blocked THEN
    RAISE EXCEPTION 'CRM_ST902_PIPELINE_DUPLICATE_ALLOWED';
  END IF;

  INSERT INTO crm.pipeline_versions(
    pipeline_id, version_no, status, config_hash, created_by
  ) VALUES (
    v_pipeline, 1, 'DRAFT', 'st902-v1', v_user
  ) RETURNING id INTO v_v1;

  v_blocked := false;
  BEGIN
    INSERT INTO crm.pipeline_versions(
      pipeline_id, version_no, status, config_hash, created_by
    ) VALUES (
      v_pipeline, 0, 'DRAFT', 'invalid', v_user
    );
  EXCEPTION WHEN check_violation THEN
    v_blocked := true;
  END;

  IF NOT v_blocked THEN
    RAISE EXCEPTION 'CRM_ST902_VERSION_ZERO_ALLOWED';
  END IF;

  INSERT INTO crm.pipeline_stages(
    pipeline_version_id, code, name, position, stage_kind
  ) VALUES (
    v_v1, 'NEW', 'New', 1, 'ACTIVE'
  ) RETURNING id INTO v_new;

  INSERT INTO crm.pipeline_stages(
    pipeline_version_id, code, name, position, stage_kind, requires_sales_link
  ) VALUES (
    v_v1, 'WON', 'Won', 2, 'WON', true
  ) RETURNING id INTO v_won;

  INSERT INTO crm.stage_transitions(
    pipeline_version_id, from_stage_id, to_stage_id
  ) VALUES (
    v_v1, v_new, v_won
  );

  v_blocked := false;
  BEGIN
    INSERT INTO crm.pipeline_stages(
      pipeline_version_id, code, name, position, stage_kind
    ) VALUES (
      v_v1, 'new', 'duplicate code', 3, 'ACTIVE'
    );
  EXCEPTION WHEN unique_violation THEN
    v_blocked := true;
  END;

  IF NOT v_blocked THEN
    RAISE EXCEPTION 'CRM_ST902_STAGE_DUPLICATE_CODE_ALLOWED';
  END IF;

  v_blocked := false;
  BEGIN
    INSERT INTO crm.pipeline_stages(
      pipeline_version_id, code, name, position, stage_kind
    ) VALUES (
      v_v1, 'OTHER', 'duplicate position', 2, 'ACTIVE'
    );
  EXCEPTION WHEN unique_violation THEN
    v_blocked := true;
  END;

  IF NOT v_blocked THEN
    RAISE EXCEPTION 'CRM_ST902_STAGE_DUPLICATE_POSITION_ALLOWED';
  END IF;

  v_blocked := false;
  BEGIN
    INSERT INTO crm.stage_transitions(
      pipeline_version_id, from_stage_id, to_stage_id
    ) VALUES (
      v_v1, v_new, v_new
    );
  EXCEPTION WHEN check_violation THEN
    v_blocked := true;
  END;

  IF NOT v_blocked THEN
    RAISE EXCEPTION 'CRM_ST902_SELF_TRANSITION_ALLOWED';
  END IF;

  INSERT INTO crm.pipeline_definitions(business_unit_id, code, name, created_by)
  VALUES (v_bu, 'ST902_OTHER', 'ST902 Other', v_user)
  RETURNING id INTO v_pipeline_2;

  INSERT INTO crm.pipeline_versions(
    pipeline_id, version_no, status, config_hash, created_by
  ) VALUES (
    v_pipeline_2, 1, 'DRAFT', 'st902-other-v1', v_user
  ) RETURNING id INTO v_other_version;

  INSERT INTO crm.pipeline_stages(
    pipeline_version_id, code, name, position, stage_kind
  ) VALUES (
    v_other_version, 'OTHER_NEW', 'Other New', 1, 'ACTIVE'
  ) RETURNING id INTO v_other_stage;

  v_blocked := false;
  BEGIN
    INSERT INTO crm.stage_transitions(
      pipeline_version_id, from_stage_id, to_stage_id
    ) VALUES (
      v_v1, v_new, v_other_stage
    );
  EXCEPTION WHEN foreign_key_violation THEN
    v_blocked := true;
  END;

  IF NOT v_blocked THEN
    RAISE EXCEPTION 'CRM_ST902_CROSS_VERSION_TRANSITION_ALLOWED';
  END IF;

  UPDATE crm.pipeline_versions
     SET status = 'PUBLISHED',
         valid_from = now(),
         published_at = now(),
         published_by = v_user
   WHERE id = v_v1;

  v_blocked := false;
  BEGIN
    UPDATE crm.pipeline_stages
       SET name = 'Mutated after publish'
     WHERE id = v_new;
  EXCEPTION WHEN others THEN
    IF sqlerrm LIKE '%CRM_PIPELINE_CONFIGURATION_IMMUTABLE%' THEN
      v_blocked := true;
    ELSE
      RAISE;
    END IF;
  END;

  IF NOT v_blocked THEN
    RAISE EXCEPTION 'CRM_ST902_PUBLISHED_STAGE_MUTATION_ALLOWED';
  END IF;

  INSERT INTO crm.pipeline_versions(
    pipeline_id, version_no, status, supersedes_version_id, config_hash, created_by
  ) VALUES (
    v_pipeline, 2, 'DRAFT', v_v1, 'st902-v2', v_user
  ) RETURNING id INTO v_v2;

  v_blocked := false;
  BEGIN
    UPDATE crm.pipeline_versions
       SET status = 'PUBLISHED',
           valid_from = now(),
           published_at = now(),
           published_by = v_user
     WHERE id = v_v2;
  EXCEPTION WHEN unique_violation THEN
    v_blocked := true;
  END;

  IF NOT v_blocked THEN
    RAISE EXCEPTION 'CRM_ST902_MULTIPLE_CURRENT_PUBLISHED_ALLOWED';
  END IF;

  UPDATE crm.pipeline_versions
     SET status = 'RETIRED'
   WHERE id = v_v1;

  UPDATE crm.pipeline_versions
     SET status = 'PUBLISHED',
         valid_from = now(),
         published_at = now(),
         published_by = v_user
   WHERE id = v_v2;

  v_blocked := false;
  BEGIN
    UPDATE crm.pipeline_versions
       SET config_hash = 'tampered'
     WHERE id = v_v2;
  EXCEPTION WHEN others THEN
    IF sqlerrm LIKE '%CRM_PIPELINE_VERSION_IMMUTABLE%' THEN
      v_blocked := true;
    ELSE
      RAISE;
    END IF;
  END;

  IF NOT v_blocked THEN
    RAISE EXCEPTION 'CRM_ST902_PUBLISHED_VERSION_MUTATION_ALLOWED';
  END IF;
END $$;

ROLLBACK;

SELECT 'CRM_PIPELINES_BEHAVIOR_PASS' AS result;
