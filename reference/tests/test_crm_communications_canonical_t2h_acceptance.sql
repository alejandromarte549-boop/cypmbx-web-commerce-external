\set ON_ERROR_STOP on
BEGIN;

DO $$
DECLARE
  v_bu uuid;
  v_user uuid := extensions.gen_random_uuid();
  v_seller_party uuid := extensions.gen_random_uuid();
  v_employee uuid;
  v_seller uuid;
  v_channel uuid;
  v_account uuid;
  v_webhook uuid;
  v_webhook2 uuid;
  v_webhook3 uuid;
  v_claim uuid;
  v_party uuid;
  v_party2 uuid;
  v_prospect uuid;
  v_conversation uuid;
  v_message uuid;
  v_created boolean;
  v_pipeline uuid;
  v_version uuid;
  v_stage_new uuid;
  v_stage_product uuid;
  v_stage_followup uuid;
  v_stage_lost uuid;
  v_opp uuid;
  v_failed boolean;
  v_exclusions text[];
  v_flow uuid;
  v_flow_version uuid;
  v_action_node uuid;
  v_end_node uuid;
  v_session uuid;
  v_action_def uuid;
  v_action_exec uuid;
  v_quote1 uuid;
  v_quote2 uuid;
  v_profile1 uuid;
  v_profile2 uuid;
  v_profile_event uuid := extensions.gen_random_uuid();
  v_projection_event uuid := extensions.gen_random_uuid();
  v_outbound_event uuid := extensions.gen_random_uuid();
  v_out_msg1 uuid;
  v_out_msg2 uuid;
  v_sla_event uuid := extensions.gen_random_uuid();
  v_sla_first boolean;
  v_sla_second boolean;
  v_projection_first boolean;
  v_projection_second boolean;
  v_count integer;
  v_other_code text;
BEGIN
  SELECT id INTO v_bu FROM platform.business_units ORDER BY created_at NULLS LAST,id LIMIT 1;
  IF v_bu IS NULL THEN RAISE EXCEPTION 'T2H_FIXTURE_REQUIRES_BUSINESS_UNIT'; END IF;
  INSERT INTO auth.users(id) VALUES(v_user);

  -- ---------------------------------------------------------------------------
  -- T2H-001..004: verified inbound dedupe + first-contact identity resolution.
  -- ---------------------------------------------------------------------------
  INSERT INTO communications.channels(code,name,capabilities,active)
    VALUES('T2H_CANONICAL','T2H Canonical','{}'::jsonb,true) RETURNING id INTO v_channel;
  INSERT INTO communications.channel_accounts(channel_id,business_unit_id,account_code,display_name,provider_code,status)
    VALUES(v_channel,v_bu,'T2H_ACCOUNT','T2H Account','TEST','ACTIVE') RETURNING id INTO v_account;

  INSERT INTO communications.webhook_events(
    channel_account_id,provider_code,external_event_id,event_type,signature_verified,status,payload,received_at
  ) VALUES(v_account,'TEST','t2h-webhook-001','MESSAGE',true,'RECEIVED','{}'::jsonb,now())
  RETURNING id INTO v_webhook;

  SELECT event_id INTO v_claim FROM communications.worker_claim_webhook_events('t2h-worker',1);
  IF v_claim IS DISTINCT FROM v_webhook THEN RAISE EXCEPTION 'T2H001_WEBHOOK_NOT_CLAIMED'; END IF;

  SELECT party_id,prospect_profile_id,conversation_id,message_id,created_party
    INTO v_party,v_prospect,v_conversation,v_message,v_created
  FROM communications.worker_process_inbound_message(
    v_webhook,'+18095550101','809-555-0101','provider-msg-001','TEXT','hola',now(),'thread-001'
  );
  IF NOT v_created OR v_party IS NULL OR v_prospect IS NULL OR v_conversation IS NULL OR v_message IS NULL THEN
    RAISE EXCEPTION 'T2H003_FIRST_INBOUND_DID_NOT_CREATE_CONTEXT';
  END IF;

  v_failed:=false;
  BEGIN
    INSERT INTO communications.webhook_events(
      channel_account_id,provider_code,external_event_id,event_type,signature_verified,status,payload
    ) VALUES(v_account,'TEST','t2h-webhook-001','MESSAGE',true,'RECEIVED','{}'::jsonb);
  EXCEPTION WHEN unique_violation THEN v_failed:=true; END;
  IF NOT v_failed THEN RAISE EXCEPTION 'T2H001_DUPLICATE_WEBHOOK_ALLOWED'; END IF;

  -- A distinct webhook carrying the same provider message must reuse the logical message and Party.
  INSERT INTO communications.webhook_events(
    channel_account_id,provider_code,external_event_id,event_type,signature_verified,status,payload,received_at
  ) VALUES(v_account,'TEST','t2h-webhook-002','MESSAGE',true,'RECEIVED','{}'::jsonb,now()+interval '1 second')
  RETURNING id INTO v_webhook2;
  SELECT event_id INTO v_claim FROM communications.worker_claim_webhook_events('t2h-worker',1);
  IF v_claim IS DISTINCT FROM v_webhook2 THEN RAISE EXCEPTION 'T2H002_SECOND_WEBHOOK_NOT_CLAIMED'; END IF;
  SELECT party_id,message_id,created_party INTO v_party2,v_out_msg1,v_created
  FROM communications.worker_process_inbound_message(
    v_webhook2,'+18095550101','809-555-0101','provider-msg-001','TEXT','hola duplicado',now(),'thread-001'
  );
  IF v_party2 IS DISTINCT FROM v_party OR v_out_msg1 IS DISTINCT FROM v_message OR v_created THEN
    RAISE EXCEPTION 'T2H002_T2H004_IDENTITY_OR_MESSAGE_DEDUPE_FAILED';
  END IF;
  SELECT count(*) INTO v_count FROM communications.messages
   WHERE channel_account_id=v_account AND provider_message_id='provider-msg-001';
  IF v_count<>1 THEN RAISE EXCEPTION 'T2H002_PROVIDER_MESSAGE_COUNT_%',v_count; END IF;

  -- Existing Party returning with a new provider message stays the same Party/context.
  INSERT INTO communications.webhook_events(
    channel_account_id,provider_code,external_event_id,event_type,signature_verified,status,payload,received_at
  ) VALUES(v_account,'TEST','t2h-webhook-003','MESSAGE',true,'RECEIVED','{}'::jsonb,now()+interval '2 seconds')
  RETURNING id INTO v_webhook3;
  SELECT event_id INTO v_claim FROM communications.worker_claim_webhook_events('t2h-worker',1);
  SELECT party_id,created_party INTO v_party2,v_created
  FROM communications.worker_process_inbound_message(
    v_webhook3,'+18095550101','809-555-0101','provider-msg-002','TEXT','regreso',now(),'thread-001'
  );
  IF v_party2 IS DISTINCT FROM v_party OR v_created THEN RAISE EXCEPTION 'T2H004_RETURNING_PARTY_DUPLICATED'; END IF;

  -- ---------------------------------------------------------------------------
  -- Opportunity fixture + canonical transition requirement guards.
  -- T2H-005 remains covered by ST-9-03 suite; T2H-006 by ST-9-02/ST-9-12.
  -- ---------------------------------------------------------------------------
  INSERT INTO crm.pipeline_definitions(business_unit_id,code,name,created_by)
    VALUES(v_bu,'T2H_MAIN','T2H Main',v_user) RETURNING id INTO v_pipeline;
  INSERT INTO crm.pipeline_versions(pipeline_id,version_no,status,config_hash,created_by)
    VALUES(v_pipeline,1,'DRAFT','t2h-main-v1',v_user) RETURNING id INTO v_version;
  INSERT INTO crm.pipeline_stages(pipeline_version_id,code,name,position,stage_kind)
    VALUES(v_version,'NEW','New',1,'ACTIVE') RETURNING id INTO v_stage_new;
  INSERT INTO crm.pipeline_stages(pipeline_version_id,code,name,position,stage_kind,requires_product)
    VALUES(v_version,'PRODUCT_SELECTED','Product Selected',2,'ACTIVE',true) RETURNING id INTO v_stage_product;
  INSERT INTO crm.pipeline_stages(pipeline_version_id,code,name,position,stage_kind,requires_next_action)
    VALUES(v_version,'FOLLOW_UP','Follow Up',3,'ACTIVE',true) RETURNING id INTO v_stage_followup;
  INSERT INTO crm.pipeline_stages(pipeline_version_id,code,name,position,stage_kind,requires_loss_reason)
    VALUES(v_version,'LOST','Lost',4,'LOST',true) RETURNING id INTO v_stage_lost;
  INSERT INTO crm.prospect_profiles(party_id,business_unit_id,first_seen_at)
    VALUES(v_party,v_bu,now())
    ON CONFLICT (party_id,business_unit_id) DO UPDATE SET updated_at=now()
    RETURNING id INTO v_prospect;
  INSERT INTO crm.opportunities(
    opportunity_no,party_id,prospect_profile_id,business_unit_id,pipeline_version_id,current_stage_id,created_by
  ) VALUES('T2H-OPP-001',v_party,v_prospect,v_bu,v_version,v_stage_new,v_user) RETURNING id INTO v_opp;

  v_failed:=false;
  BEGIN PERFORM crm.assert_opportunity_stage_requirements(v_opp,v_stage_product,null,null);
  EXCEPTION WHEN others THEN v_failed := sqlerrm='CRM_STAGE_PRODUCT_REQUIRED'; END;
  IF NOT v_failed THEN RAISE EXCEPTION 'T2H007_PRODUCT_SELECTED_WITHOUT_PRODUCT_ALLOWED'; END IF;

  v_failed:=false;
  BEGIN PERFORM crm.assert_opportunity_stage_requirements(v_opp,v_stage_followup,null,null);
  EXCEPTION WHEN others THEN v_failed := sqlerrm='CRM_NEXT_ACTION_REQUIRED'; END;
  IF NOT v_failed THEN RAISE EXCEPTION 'T2H008_FOLLOW_UP_WITHOUT_DUE_TASK_ALLOWED'; END IF;

  SELECT lr.code INTO v_other_code FROM crm.loss_reasons lr
   WHERE lr.business_unit_id=v_bu AND lr.code='OTHER' AND lr.active LIMIT 1;
  IF v_other_code IS NULL THEN
    INSERT INTO crm.loss_reasons(business_unit_id,code,name,requires_explanation,active)
      VALUES(v_bu,'OTHER','Other',true,true);
    v_other_code:='OTHER';
  END IF;
  v_failed:=false;
  BEGIN PERFORM crm.assert_opportunity_stage_requirements(v_opp,v_stage_lost,null,null);
  EXCEPTION WHEN others THEN v_failed := sqlerrm='CRM_STAGE_LOSS_REASON_REQUIRED'; END;
  IF NOT v_failed THEN RAISE EXCEPTION 'T2H009_LOST_WITHOUT_REASON_ALLOWED'; END IF;
  v_failed:=false;
  BEGIN PERFORM crm.assert_opportunity_stage_requirements(v_opp,v_stage_lost,v_other_code,null);
  EXCEPTION WHEN others THEN v_failed := sqlerrm='CRM_LOSS_REASON_EXPLANATION_REQUIRED'; END;
  IF NOT v_failed THEN RAISE EXCEPTION 'T2H009_OTHER_WITHOUT_EXPLANATION_ALLOWED'; END IF;

  -- T2H-010: eligibility excludes inactive/out-of-shift/leave/suspended/over-capacity.
  SELECT crm.worker_assignment_exclusion_codes(false,false,true,true,25,25) INTO v_exclusions;
  IF NOT (v_exclusions @> ARRAY['SELLER_INACTIVE','OUTSIDE_SCHEDULE','ON_LEAVE','SUSPENDED','OVER_CAPACITY']::text[]) THEN
    RAISE EXCEPTION 'T2H010_ASSIGNMENT_EXCLUSIONS_INCOMPLETE_%',v_exclusions;
  END IF;

  -- ---------------------------------------------------------------------------
  -- T2H-019: allowed bot Sales quotation action is idempotent.
  -- ---------------------------------------------------------------------------
  INSERT INTO customer.parties(id,party_type,display_name,status,created_by)
    VALUES(v_seller_party,'PERSON','T2H Seller','ACTIVE',v_user);
  INSERT INTO people.employees(person_party_id,employee_code,status)
    VALUES(v_seller_party,'T2H-E1','ACTIVE') RETURNING id INTO v_employee;
  INSERT INTO commercial.seller_profiles(employee_id,user_id,business_unit_id,seller_code,status,created_by)
    VALUES(v_employee,v_user,v_bu,'T2H-S1','ACTIVE',v_user) RETURNING id INTO v_seller;

  INSERT INTO communications.bot_flows(business_unit_id,code,name,purpose_domain,created_by)
    VALUES(v_bu,'T2H_FLOW','T2H Flow','CRM',v_user) RETURNING id INTO v_flow;
  INSERT INTO communications.bot_flow_versions(flow_id,version_no,status,config_hash,created_by)
    VALUES(v_flow,1,'DRAFT','t2h-flow-v1',v_user) RETURNING id INTO v_flow_version;
  INSERT INTO communications.bot_flow_nodes(flow_version_id,node_key,node_type)
    VALUES(v_flow_version,'ACTION','DOMAIN_ACTION') RETURNING id INTO v_action_node;
  INSERT INTO communications.bot_flow_nodes(flow_version_id,node_key,node_type)
    VALUES(v_flow_version,'END','END') RETURNING id INTO v_end_node;
  UPDATE communications.bot_flow_versions SET entry_node_id=v_action_node WHERE id=v_flow_version;
  INSERT INTO communications.bot_flow_edges(flow_version_id,from_node_id,to_node_id,edge_key)
    VALUES(v_flow_version,v_action_node,v_end_node,'NEXT');
  UPDATE communications.bot_flow_versions SET status='IN_REVIEW' WHERE id=v_flow_version;
  UPDATE communications.bot_flow_versions SET status='APPROVED',approved_by=v_user,approved_at=now() WHERE id=v_flow_version;
  UPDATE communications.bot_flow_versions SET status='PUBLISHED',published_at=now() WHERE id=v_flow_version;
  INSERT INTO communications.bot_sessions(conversation_id,flow_id,flow_version_id,current_node_id,status)
    VALUES(v_conversation,v_flow,v_flow_version,v_action_node,'ACTIVE_BOT') RETURNING id INTO v_session;
  INSERT INTO communications.bot_action_definitions(code,owner_domain,command_name,risk_level)
    VALUES('T2H_SALES_QUOTE','SALES','CREATE_QUOTATION','STANDARD_WRITE') RETURNING id INTO v_action_def;
  INSERT INTO communications.bot_action_executions(
    bot_session_id,node_id,action_definition_id,idempotency_key,request_json,status
  ) VALUES(v_session,v_action_node,v_action_def,'t2h-sales-quote-1','{}'::jsonb,'STARTED') RETURNING id INTO v_action_exec;

  SELECT sales.worker_create_quotation_from_bot_action(
    v_action_exec,v_bu,v_party,v_seller,'T2H-Q-001',v_opp
  ) INTO v_quote1;
  SELECT sales.worker_create_quotation_from_bot_action(
    v_action_exec,v_bu,v_party,v_seller,'T2H-Q-001',v_opp
  ) INTO v_quote2;
  IF v_quote1 IS NULL OR v_quote2 IS DISTINCT FROM v_quote1 THEN RAISE EXCEPTION 'T2H019_QUOTATION_RETRY_NOT_IDEMPOTENT'; END IF;
  SELECT count(*) INTO v_count FROM sales.quotations WHERE business_unit_id=v_bu AND quotation_number='T2H-Q-001';
  IF v_count<>1 THEN RAISE EXCEPTION 'T2H019_QUOTATION_COUNT_%',v_count; END IF;

  -- T2H-020: first quotation event activates exactly one Customer profile; CRM only projects it.
  SELECT customer.worker_activate_profile_from_sales_quotation(v_profile_event,v_quote1) INTO v_profile1;
  SELECT customer.worker_activate_profile_from_sales_quotation(v_profile_event,v_quote1) INTO v_profile2;
  IF v_profile1 IS NULL OR v_profile2 IS DISTINCT FROM v_profile1 THEN RAISE EXCEPTION 'T2H020_PROFILE_RETRY_NOT_IDEMPOTENT'; END IF;
  SELECT count(*) INTO v_count FROM customer.customer_profiles WHERE party_id=v_party AND business_unit_id=v_bu;
  IF v_count<>1 THEN RAISE EXCEPTION 'T2H020_CUSTOMER_PROFILE_COUNT_%',v_count; END IF;
  SELECT crm.worker_apply_customer_profile_activated(v_projection_event,v_party,v_bu,v_profile1) INTO v_projection_first;
  SELECT crm.worker_apply_customer_profile_activated(v_projection_event,v_party,v_bu,v_profile1) INTO v_projection_second;
  IF NOT v_projection_first OR v_projection_second THEN RAISE EXCEPTION 'T2H020_CRM_PROFILE_PROJECTION_DEDUPE_FAILED'; END IF;
  IF (SELECT customer_profile_id FROM crm.prospect_profiles WHERE id=v_prospect) IS DISTINCT FROM v_profile1 THEN
    RAISE EXCEPTION 'T2H020_CRM_PROFILE_PROJECTION_MISSING';
  END IF;

  -- T2H-022: outbound retry creates one logical message.
  SELECT communications.worker_enqueue_outbound_message(v_outbound_event,v_conversation,'TEXT','respuesta','{}'::jsonb) INTO v_out_msg1;
  SELECT communications.worker_enqueue_outbound_message(v_outbound_event,v_conversation,'TEXT','respuesta','{}'::jsonb) INTO v_out_msg2;
  IF v_out_msg1 IS NULL OR v_out_msg2 IS DISTINCT FROM v_out_msg1 THEN RAISE EXCEPTION 'T2H022_OUTBOUND_RETRY_NOT_IDEMPOTENT'; END IF;
  SELECT count(*) INTO v_count FROM communications.messages
   WHERE metadata->>'source_event_id'=v_outbound_event::text;
  IF v_count<>1 THEN RAISE EXCEPTION 'T2H022_OUTBOUND_MESSAGE_COUNT_%',v_count; END IF;

  -- T2H-024: SLA worker rerun emits exactly one Tasks-owned request.
  SELECT crm.worker_request_sla_task(v_sla_event,v_opp,'FIRST_RESPONSE',now()+interval '30 minutes','{}'::jsonb) INTO v_sla_first;
  SELECT crm.worker_request_sla_task(v_sla_event,v_opp,'FIRST_RESPONSE',now()+interval '30 minutes','{}'::jsonb) INTO v_sla_second;
  IF NOT v_sla_first OR v_sla_second THEN RAISE EXCEPTION 'T2H024_SLA_RETRY_NOT_IDEMPOTENT'; END IF;
  SELECT count(*) INTO v_count FROM events.outbox
   WHERE event_type='task.create_requested' AND aggregate_id=v_opp AND idempotency_key='crm-sla-task:'||v_sla_event::text;
  IF v_count<>1 THEN RAISE EXCEPTION 'T2H024_TASK_REQUEST_COUNT_%',v_count; END IF;
END $$;

ROLLBACK;
SELECT 'CRM_COMMUNICATIONS_CANONICAL_T2H_BEHAVIOR_PASS' AS result;
