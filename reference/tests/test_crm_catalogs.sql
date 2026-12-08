\set ON_ERROR_STOP on

BEGIN;

DO $$
DECLARE
  v_bu uuid;
  v_global_source uuid;
  v_scoped_source uuid;
  v_dup_blocked boolean := false;
BEGIN
  SELECT id INTO v_bu
  FROM platform.business_units
  ORDER BY created_at NULLS LAST, id
  LIMIT 1;

  IF v_bu IS NULL THEN
    RAISE EXCEPTION 'CRM_ST901_TEST_FIXTURE_REQUIRES_BUSINESS_UNIT';
  END IF;

  INSERT INTO crm.sources(code, name, platform_code)
  VALUES ('ST901_WEB', 'ST901 Global Web', 'WEB')
  RETURNING id INTO v_global_source;

  INSERT INTO crm.sources(business_unit_id, code, name, platform_code)
  VALUES (v_bu, 'ST901_WEB', 'ST901 Scoped Web', 'WEB')
  RETURNING id INTO v_scoped_source;

  IF v_global_source = v_scoped_source THEN
    RAISE EXCEPTION 'CRM_ST901_SOURCE_SCOPE_ID_COLLISION';
  END IF;

  BEGIN
    INSERT INTO crm.sources(code, name)
    VALUES ('st901_web', 'duplicate global');
  EXCEPTION WHEN unique_violation THEN
    v_dup_blocked := true;
  END;

  IF NOT v_dup_blocked THEN
    RAISE EXCEPTION 'CRM_ST901_GLOBAL_SOURCE_DUPLICATE_ALLOWED';
  END IF;

  v_dup_blocked := false;
  BEGIN
    INSERT INTO crm.sources(business_unit_id, code, name)
    VALUES (v_bu, 'st901_web', 'duplicate scoped');
  EXCEPTION WHEN unique_violation THEN
    v_dup_blocked := true;
  END;

  IF NOT v_dup_blocked THEN
    RAISE EXCEPTION 'CRM_ST901_SCOPED_SOURCE_DUPLICATE_ALLOWED';
  END IF;

  INSERT INTO crm.tags(business_unit_id, code, name)
  VALUES (v_bu, 'ST901_PRIORITY', 'ST901 Priority');

  v_dup_blocked := false;
  BEGIN
    INSERT INTO crm.tags(business_unit_id, code, name)
    VALUES (v_bu, 'st901_priority', 'duplicate tag');
  EXCEPTION WHEN unique_violation THEN
    v_dup_blocked := true;
  END;

  IF NOT v_dup_blocked THEN
    RAISE EXCEPTION 'CRM_ST901_TAG_DUPLICATE_ALLOWED';
  END IF;

  INSERT INTO crm.loss_reasons(business_unit_id, code, name, requires_explanation)
  VALUES (v_bu, 'ST901_OTHER', 'ST901 Other', true);

  v_dup_blocked := false;
  BEGIN
    INSERT INTO crm.loss_reasons(business_unit_id, code, name)
    VALUES (v_bu, 'st901_other', 'duplicate loss reason');
  EXCEPTION WHEN unique_violation THEN
    v_dup_blocked := true;
  END;

  IF NOT v_dup_blocked THEN
    RAISE EXCEPTION 'CRM_ST901_LOSS_REASON_DUPLICATE_ALLOWED';
  END IF;

  IF (SELECT requires_explanation FROM crm.loss_reasons WHERE business_unit_id = v_bu AND code = 'ST901_OTHER') IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'CRM_ST901_LOSS_REASON_EXPLANATION_FLAG_INVALID';
  END IF;
END $$;

ROLLBACK;

SELECT 'CRM_CATALOGS_BEHAVIOR_PASS' AS result;
