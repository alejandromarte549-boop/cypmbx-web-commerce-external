\set ON_ERROR_STOP on

BEGIN;

DO $$
DECLARE
  v_failed boolean;
BEGIN
  -- Every curated command must fail closed without an authenticated/request actor.
  PERFORM set_config('app.actor_user_id','',true);

  v_failed:=false;
  BEGIN PERFORM api.crm_assign_opportunity(gen_random_uuid(),gen_random_uuid(),null,null); EXCEPTION WHEN others THEN v_failed := position('AUTH_REQUIRED' in SQLERRM)>0; END;
  IF NOT v_failed THEN RAISE EXCEPTION 'crm_assign_opportunity did not fail AUTH_REQUIRED'; END IF;

  v_failed:=false;
  BEGIN PERFORM api.crm_advance_opportunity_stage(gen_random_uuid(),gen_random_uuid(),null,null,null); EXCEPTION WHEN others THEN v_failed := position('AUTH_REQUIRED' in SQLERRM)>0; END;
  IF NOT v_failed THEN RAISE EXCEPTION 'crm_advance_opportunity_stage did not fail AUTH_REQUIRED'; END IF;

  v_failed:=false;
  BEGIN PERFORM api.communication_send_message(gen_random_uuid(),'TEXT','test',null,null,null); EXCEPTION WHEN others THEN v_failed := position('AUTH_REQUIRED' in SQLERRM)>0; END;
  IF NOT v_failed THEN RAISE EXCEPTION 'communication_send_message did not fail AUTH_REQUIRED'; END IF;

  v_failed:=false;
  BEGIN PERFORM api.bot_start_session(gen_random_uuid(),'TEST',null); EXCEPTION WHEN others THEN v_failed := position('AUTH_REQUIRED' in SQLERRM)>0; END;
  IF NOT v_failed THEN RAISE EXCEPTION 'bot_start_session did not fail AUTH_REQUIRED'; END IF;

  v_failed:=false;
  BEGIN PERFORM api.bot_advance_session(gen_random_uuid(),gen_random_uuid(),gen_random_uuid(),'node_completed',null,null,null); EXCEPTION WHEN others THEN v_failed := position('AUTH_REQUIRED' in SQLERRM)>0; END;
  IF NOT v_failed THEN RAISE EXCEPTION 'bot_advance_session did not fail AUTH_REQUIRED'; END IF;

  v_failed:=false;
  BEGIN PERFORM api.bot_request_handoff(gen_random_uuid(),'QUEUE',null,'TEST_QUEUE',null,'TEST',null); EXCEPTION WHEN others THEN v_failed := position('AUTH_REQUIRED' in SQLERRM)>0; END;
  IF NOT v_failed THEN RAISE EXCEPTION 'bot_request_handoff did not fail AUTH_REQUIRED'; END IF;

  v_failed:=false;
  BEGIN PERFORM api.bot_accept_handoff(gen_random_uuid()); EXCEPTION WHEN others THEN v_failed := position('AUTH_REQUIRED' in SQLERRM)>0; END;
  IF NOT v_failed THEN RAISE EXCEPTION 'bot_accept_handoff did not fail AUTH_REQUIRED'; END IF;

  v_failed:=false;
  BEGIN PERFORM api.bot_resume_session(gen_random_uuid()); EXCEPTION WHEN others THEN v_failed := position('AUTH_REQUIRED' in SQLERRM)>0; END;
  IF NOT v_failed THEN RAISE EXCEPTION 'bot_resume_session did not fail AUTH_REQUIRED'; END IF;
END $$;

-- Curated views must be queryable by the migration owner while remaining browser-ungranted.
SELECT count(*) FROM api.crm_opportunity_worklist_v;
SELECT count(*) FROM api.communication_inbox_v;
SELECT count(*) FROM api.bot_session_status_v;
SELECT count(*) FROM api.message_template_catalog_v;

-- Permission references are fail-closed before ST-9-13 seeds.
DO $$
DECLARE
  v_actor uuid:=gen_random_uuid();
  v_failed boolean:=false;
BEGIN
  PERFORM set_config('app.actor_user_id',v_actor::text,true);
  BEGIN
    PERFORM api.bot_start_session(gen_random_uuid(),'TEST',null);
  EXCEPTION WHEN others THEN
    -- With a synthetic actor and unknown conversation, NOT_FOUND must occur before any write.
    v_failed := position('NOT_FOUND' in SQLERRM)>0;
  END;
  IF NOT v_failed THEN RAISE EXCEPTION 'bot_start_session did not fail closed before write'; END IF;
END $$;

ROLLBACK;

SELECT 'ST-9-12 API Commands / Curated Views behavioral verification PASS' AS result;
