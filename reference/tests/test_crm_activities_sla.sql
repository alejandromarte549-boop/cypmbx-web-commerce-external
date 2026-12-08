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
  v_activity_type uuid;
  v_activity uuid;
  v_note1 uuid;
  v_note2 uuid;
  v_policy uuid;
  v_blocked boolean;
BEGIN
  SELECT id INTO v_bu FROM platform.business_units ORDER BY created_at NULLS LAST,id LIMIT 1;
  IF v_bu IS NULL THEN RAISE EXCEPTION 'CRM_ST905_TEST_FIXTURE_REQUIRES_BUSINESS_UNIT'; END IF;

  INSERT INTO auth.users(id) VALUES (v_user);
  INSERT INTO customer.parties(id,party_type,display_name,status,created_by) VALUES (v_party,'PERSON','ST905 Party','ACTIVE',v_user);

  INSERT INTO crm.pipeline_definitions(business_unit_id,code,name,created_by) VALUES (v_bu,'ST905_MAIN','ST905 Main',v_user) RETURNING id INTO v_pipeline;
  INSERT INTO crm.pipeline_versions(pipeline_id,version_no,status,config_hash,created_by) VALUES (v_pipeline,1,'DRAFT','st905-v1',v_user) RETURNING id INTO v_version;
  INSERT INTO crm.pipeline_stages(pipeline_version_id,code,name,position,stage_kind) VALUES (v_version,'NEW','New',1,'ACTIVE') RETURNING id INTO v_stage;
  INSERT INTO crm.prospect_profiles(party_id,business_unit_id,first_seen_at) VALUES (v_party,v_bu,now()) RETURNING id INTO v_prospect;
  INSERT INTO crm.opportunities(opportunity_no,party_id,prospect_profile_id,business_unit_id,pipeline_version_id,current_stage_id,created_by)
    VALUES ('ST905-OPP-001',v_party,v_prospect,v_bu,v_version,v_stage,v_user) RETURNING id INTO v_opp;

  INSERT INTO crm.activity_types(business_unit_id,code,name) VALUES (v_bu,'CALL','Call') RETURNING id INTO v_activity_type;

  v_blocked:=false;
  BEGIN INSERT INTO crm.activity_types(business_unit_id,code,name) VALUES (v_bu,'call','Duplicate');
  EXCEPTION WHEN unique_violation THEN v_blocked:=true; END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'CRM_ST905_ACTIVITY_TYPE_SCOPE_DUPLICATE_ALLOWED'; END IF;

  INSERT INTO crm.activities(party_id,opportunity_id,activity_type_id,actor_user_id,result_code,notes,occurred_at)
    VALUES (v_party,v_opp,v_activity_type,v_user,'CONNECTED','Historical activity',now()) RETURNING id INTO v_activity;

  v_blocked:=false;
  BEGIN DELETE FROM crm.activities WHERE id=v_activity;
  EXCEPTION WHEN raise_exception THEN v_blocked:=true; END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'CRM_ST905_ACTIVITY_DELETE_ALLOWED'; END IF;

  INSERT INTO crm.notes(party_id,opportunity_id,created_by,visibility_scope,body)
    VALUES (v_party,v_opp,v_user,'OWNER','Original note') RETURNING id INTO v_note1;
  INSERT INTO crm.notes(party_id,opportunity_id,created_by,visibility_scope,body,supersedes_note_id)
    VALUES (v_party,v_opp,v_user,'TEAM','Corrected note',v_note1) RETURNING id INTO v_note2;
  IF (SELECT supersedes_note_id FROM crm.notes WHERE id=v_note2)<>v_note1 THEN RAISE EXCEPTION 'CRM_ST905_NOTE_SUPERSESSION_NOT_PRESERVED'; END IF;

  v_blocked:=false;
  BEGIN INSERT INTO crm.notes(created_by,visibility_scope,body) VALUES (v_user,'OWNER','No subject');
  EXCEPTION WHEN check_violation THEN v_blocked:=true; END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'CRM_ST905_NOTE_WITHOUT_SUBJECT_ALLOWED'; END IF;

  v_blocked:=false;
  BEGIN INSERT INTO crm.notes(party_id,created_by,visibility_scope,body) VALUES (v_party,v_user,'PUBLIC','Invalid visibility');
  EXCEPTION WHEN check_violation THEN v_blocked:=true; END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'CRM_ST905_INVALID_NOTE_VISIBILITY_ALLOWED'; END IF;

  INSERT INTO crm.sla_policy_versions(business_unit_id,version_no,status,pipeline_version_id,priority_code,config_json)
    VALUES (v_bu,1,'DRAFT',v_version,'HIGH','{}'::jsonb) RETURNING id INTO v_policy;

  IF (SELECT new_lead_alert_minutes FROM crm.sla_policy_versions WHERE id=v_policy) IS NOT NULL THEN RAISE EXCEPTION 'CRM_ST905_SLA_THRESHOLD_INVENTED'; END IF;

  v_blocked:=false;
  BEGIN INSERT INTO crm.sla_policy_versions(business_unit_id,version_no,status,new_lead_alert_minutes) VALUES (v_bu,2,'DRAFT',-1);
  EXCEPTION WHEN check_violation THEN v_blocked:=true; END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'CRM_ST905_NEGATIVE_SLA_ALLOWED'; END IF;

  INSERT INTO crm.opportunity_sla_state(opportunity_id,next_action_due_at,policy_version_id,computed_at)
    VALUES (v_opp,now()+interval '1 hour',v_policy,now());
  IF NOT EXISTS (SELECT 1 FROM crm.opportunity_sla_state WHERE opportunity_id=v_opp AND policy_version_id=v_policy) THEN RAISE EXCEPTION 'CRM_ST905_SLA_PROJECTION_NOT_PERSISTED'; END IF;

  v_blocked:=false;
  BEGIN UPDATE crm.opportunity_sla_state SET next_action_task_id=extensions.gen_random_uuid() WHERE opportunity_id=v_opp;
  EXCEPTION WHEN foreign_key_violation THEN v_blocked:=true; END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'CRM_ST905_INVALID_TASK_REFERENCE_ALLOWED'; END IF;
END $$;
ROLLBACK;
SELECT 'CRM_ACTIVITIES_SLA_BEHAVIOR_PASS' AS result;
