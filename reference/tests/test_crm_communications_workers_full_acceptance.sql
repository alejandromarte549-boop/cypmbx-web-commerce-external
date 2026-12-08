\set ON_ERROR_STOP on

BEGIN;
DO $$
DECLARE
  v_bu uuid;
  v_user uuid := extensions.gen_random_uuid();
  v_party uuid := extensions.gen_random_uuid();
  v_channel uuid;
  v_account uuid;
  v_webhook uuid;
  v_webhook_ok uuid;
  v_claimed uuid;
  v_terminal boolean;
  v_pipeline uuid;
  v_version uuid;
  v_stage uuid;
  v_prospect uuid;
  v_opp uuid;
  v_event uuid := extensions.gen_random_uuid();
  v_first boolean;
  v_second boolean;
  v_count integer;
  i integer;
BEGIN
  SELECT id INTO v_bu FROM platform.business_units ORDER BY created_at NULLS LAST,id LIMIT 1;
  IF v_bu IS NULL THEN RAISE EXCEPTION 'ST915_TEST_REQUIRES_BUSINESS_UNIT'; END IF;

  -- Webhook worker: verified-only claim, retries, terminal dead-letter and success path.
  INSERT INTO communications.channels(code,name,capabilities,active)
    VALUES ('ST915_TEST','ST915 Test','{}'::jsonb,true)
    RETURNING id INTO v_channel;
  INSERT INTO communications.channel_accounts(channel_id,business_unit_id,account_code,display_name,provider_code,status)
    VALUES (v_channel,v_bu,'ST915_ACCOUNT','ST915 Account','TEST','ACTIVE')
    RETURNING id INTO v_account;

  INSERT INTO communications.webhook_events(
    channel_account_id,provider_code,external_event_id,event_type,signature_verified,status,payload,received_at
  ) VALUES (
    v_account,'TEST','st915-retry','MESSAGE',true,'RECEIVED','{"case":"retry"}'::jsonb,now()-interval '2 hours'
  ) RETURNING id INTO v_webhook;

  SELECT event_id INTO v_claimed
  FROM communications.worker_claim_webhook_events('st915-worker',1);
  IF v_claimed IS DISTINCT FROM v_webhook THEN RAISE EXCEPTION 'ST915_WEBHOOK_NOT_CLAIMED'; END IF;

  FOR i IN 1..4 LOOP
    SELECT communications.worker_mark_webhook_failed(v_webhook,'retry-'||i) INTO v_terminal;
    IF v_terminal THEN RAISE EXCEPTION 'ST915_WEBHOOK_DEAD_LETTERED_TOO_EARLY_%',i; END IF;
    SELECT event_id INTO v_claimed FROM communications.worker_claim_webhook_events('st915-worker',1);
    IF v_claimed IS DISTINCT FROM v_webhook THEN RAISE EXCEPTION 'ST915_WEBHOOK_RETRY_NOT_RECLAIMED_%',i; END IF;
  END LOOP;

  SELECT communications.worker_mark_webhook_failed(v_webhook,'retry-exhausted') INTO v_terminal;
  IF NOT v_terminal THEN RAISE EXCEPTION 'ST915_WEBHOOK_NOT_TERMINAL_AT_ATTEMPT_5'; END IF;
  IF (SELECT attempts FROM communications.webhook_events WHERE id=v_webhook) <> 5 THEN
    RAISE EXCEPTION 'ST915_WEBHOOK_ATTEMPT_COUNT_INVALID';
  END IF;
  SELECT count(*) INTO v_count FROM events.dead_letters
   WHERE source_type='WEBHOOK' AND event_id=v_webhook AND status='OPEN';
  IF v_count <> 1 THEN RAISE EXCEPTION 'ST915_WEBHOOK_DEAD_LETTER_COUNT_%',v_count; END IF;

  -- Exhausted webhook cannot be claimed again.
  SELECT count(*) INTO v_count
  FROM communications.worker_claim_webhook_events('st915-worker',20) c
  WHERE c.event_id=v_webhook;
  IF v_count <> 0 THEN RAISE EXCEPTION 'ST915_EXHAUSTED_WEBHOOK_RECLAIMED'; END IF;

  INSERT INTO communications.webhook_events(
    channel_account_id,provider_code,external_event_id,event_type,signature_verified,status,payload,received_at
  ) VALUES (
    v_account,'TEST','st915-success','MESSAGE',true,'RECEIVED','{"case":"success"}'::jsonb,now()-interval '1 hour'
  ) RETURNING id INTO v_webhook_ok;
  SELECT event_id INTO v_claimed FROM communications.worker_claim_webhook_events('st915-worker',1);
  IF v_claimed IS DISTINCT FROM v_webhook_ok THEN RAISE EXCEPTION 'ST915_SUCCESS_WEBHOOK_NOT_CLAIMED'; END IF;
  PERFORM communications.worker_mark_webhook_processed(v_webhook_ok);
  IF (SELECT status FROM communications.webhook_events WHERE id=v_webhook_ok) <> 'PROCESSED' THEN
    RAISE EXCEPTION 'ST915_WEBHOOK_SUCCESS_NOT_PROCESSED';
  END IF;

  -- SLA worker: one canonical Tasks request per source event (T2H-024).
  INSERT INTO auth.users(id) VALUES (v_user);
  INSERT INTO customer.parties(id,party_type,display_name,status,created_by)
    VALUES (v_party,'PERSON','ST915 Party','ACTIVE',v_user);
  INSERT INTO crm.pipeline_definitions(business_unit_id,code,name,created_by)
    VALUES (v_bu,'ST915_MAIN','ST915 Main',v_user) RETURNING id INTO v_pipeline;
  INSERT INTO crm.pipeline_versions(pipeline_id,version_no,status,config_hash,created_by)
    VALUES (v_pipeline,1,'DRAFT','st915-v1',v_user) RETURNING id INTO v_version;
  INSERT INTO crm.pipeline_stages(pipeline_version_id,code,name,position,stage_kind)
    VALUES (v_version,'NEW','New',1,'ACTIVE') RETURNING id INTO v_stage;
  INSERT INTO crm.prospect_profiles(party_id,business_unit_id,first_seen_at)
    VALUES (v_party,v_bu,now()) RETURNING id INTO v_prospect;
  INSERT INTO crm.opportunities(opportunity_no,party_id,prospect_profile_id,business_unit_id,pipeline_version_id,current_stage_id,created_by)
    VALUES ('ST915-OPP-001',v_party,v_prospect,v_bu,v_version,v_stage,v_user) RETURNING id INTO v_opp;

  SELECT crm.worker_request_sla_task(v_event,v_opp,'FIRST_RESPONSE',now()+interval '30 minutes','{"severity":"HIGH"}'::jsonb) INTO v_first;
  SELECT crm.worker_request_sla_task(v_event,v_opp,'FIRST_RESPONSE',now()+interval '30 minutes','{"severity":"HIGH"}'::jsonb) INTO v_second;
  IF NOT v_first OR v_second THEN RAISE EXCEPTION 'T2H024_SLA_DEDUPE_RESULT_INVALID'; END IF;

  SELECT count(*) INTO v_count FROM events.inbox
   WHERE consumer_name='crm.sla.task-request' AND event_id=v_event AND status='PROCESSED';
  IF v_count <> 1 THEN RAISE EXCEPTION 'T2H024_SLA_INBOX_COUNT_%',v_count; END IF;
  SELECT count(*) INTO v_count FROM events.outbox
   WHERE event_type='task.create_requested' AND aggregate_domain='CRM'
     AND aggregate_id=v_opp AND idempotency_key='crm-sla-task:'||v_event::text;
  IF v_count <> 1 THEN RAISE EXCEPTION 'T2H024_TASK_REQUEST_OUTBOX_COUNT_%',v_count; END IF;

  IF communications.worker_health() IS NULL OR crm.worker_health() IS NULL THEN
    RAISE EXCEPTION 'ST915_WORKER_HEALTH_SURFACE_NULL';
  END IF;
END $$;
ROLLBACK;

SELECT 'CRM_COMMUNICATIONS_ST915_WORKERS_BEHAVIOR_PASS' AS result;
