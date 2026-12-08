-- CYPMBX FASE 9 / ST-9-14 — RLS / Grants / Private Broadcast
-- Canonical sources: 14_FASE_2H + 14A + 14B.

DO $$
DECLARE r record; v_role text; v_policy text;
BEGIN
  FOR r IN
    SELECT n.nspname schema_name,c.relname table_name
    FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE c.relkind='r' AND n.nspname IN ('crm','communications')
    ORDER BY n.nspname,c.relname
  LOOP
    EXECUTE format('ALTER TABLE %I.%I ENABLE ROW LEVEL SECURITY',r.schema_name,r.table_name);
    FOREACH v_role IN ARRAY ARRAY['app_api','app_worker'] LOOP
      IF EXISTS (
        SELECT 1 FROM information_schema.role_table_grants g
        WHERE g.table_schema=r.schema_name AND g.table_name=r.table_name AND g.grantee=v_role
      ) AND NOT EXISTS (
        SELECT 1 FROM pg_policies p
        WHERE p.schemaname=r.schema_name AND p.tablename=r.table_name
          AND v_role::name=ANY(p.roles)
      ) THEN
        v_policy:=left(format('st914_%s_%s',v_role,r.table_name),63);
        EXECUTE format('CREATE POLICY %I ON %I.%I FOR ALL TO %I USING (true) WITH CHECK (true)',
          v_policy,r.schema_name,r.table_name,v_role);
      END IF;
    END LOOP;
  END LOOP;
END $$;

REVOKE ALL ON SCHEMA crm FROM public,anon,authenticated;
REVOKE ALL ON SCHEMA communications FROM public,anon,authenticated;
REVOKE ALL ON ALL TABLES IN SCHEMA crm FROM public,anon,authenticated;
REVOKE ALL ON ALL TABLES IN SCHEMA communications FROM public,anon,authenticated;

CREATE OR REPLACE FUNCTION crm.actor_can_read_opportunity(p_opportunity_id uuid)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $$
DECLARE v_actor uuid:=iam.current_actor_user_id(); v_bu uuid; v_seller uuid;
BEGIN
  IF v_actor IS NULL OR p_opportunity_id IS NULL THEN RETURN false; END IF;
  SELECT o.business_unit_id,o.assigned_seller_id INTO v_bu,v_seller
  FROM crm.opportunities o WHERE o.id=p_opportunity_id;
  IF NOT FOUND THEN RETURN false; END IF;
  IF v_seller IS NOT NULL AND EXISTS (
    SELECT 1 FROM commercial.seller_profiles sp
    WHERE sp.id=v_seller AND sp.user_id=v_actor AND sp.status='ACTIVE'
  ) THEN RETURN true; END IF;
  RETURN iam.has_permission('CRM.OPPORTUNITY.ASSIGN',null,v_bu,null)
      OR iam.has_permission('CRM.OPPORTUNITY.STAGE',null,v_bu,null);
END $$;

CREATE OR REPLACE FUNCTION communications.actor_can_read_conversation(p_conversation_id uuid)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $$
DECLARE v_actor uuid:=iam.current_actor_user_id(); v_bu uuid; v_party uuid; v_owner uuid;
BEGIN
  IF v_actor IS NULL OR p_conversation_id IS NULL THEN RETURN false; END IF;
  SELECT c.business_unit_id,c.customer_party_id,c.current_owner_user_id
    INTO v_bu,v_party,v_owner FROM communications.conversations c WHERE c.id=p_conversation_id;
  IF NOT FOUND THEN RETURN false; END IF;
  IF v_owner=v_actor THEN RETURN true; END IF;
  IF EXISTS (SELECT 1 FROM communications.conversation_participants cp
             WHERE cp.conversation_id=p_conversation_id AND cp.user_id=v_actor AND cp.status='ACTIVE')
  THEN RETURN true; END IF;
  IF v_party IS NOT NULL AND EXISTS (
    SELECT 1 FROM iam.user_party_links upl
    WHERE upl.user_id=v_actor AND upl.party_id=v_party AND upl.status='ACTIVE'
      AND upl.valid_from<=now() AND (upl.valid_until IS NULL OR upl.valid_until>now())
  ) THEN RETURN true; END IF;
  RETURN iam.has_permission('COMMUNICATION.READ_TEAM',null,v_bu,null)
      OR iam.has_permission('COMMUNICATION.ADMIN',null,v_bu,null);
END $$;

CREATE OR REPLACE FUNCTION communications.actor_can_read_template(p_template_id uuid)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $$
DECLARE v_actor uuid:=iam.current_actor_user_id(); v_bu uuid; v_active boolean;
BEGIN
  IF v_actor IS NULL OR p_template_id IS NULL THEN RETURN false; END IF;
  SELECT t.business_unit_id,t.active INTO v_bu,v_active
  FROM communications.message_templates t WHERE t.id=p_template_id;
  IF NOT FOUND OR NOT v_active THEN RETURN false; END IF;
  IF v_bu IS NULL THEN
    RETURN EXISTS (SELECT 1 FROM iam.memberships m
                   WHERE m.user_id=v_actor AND m.status='ACTIVE'
                     AND m.valid_from<=now() AND (m.valid_until IS NULL OR m.valid_until>now()));
  END IF;
  RETURN iam.has_permission('COMMUNICATION.SEND',null,v_bu,null)
      OR iam.has_permission('COMMUNICATION.READ_TEAM',null,v_bu,null)
      OR iam.has_permission('COMMUNICATION.ADMIN',null,v_bu,null);
END $$;

REVOKE ALL ON FUNCTION crm.actor_can_read_opportunity(uuid) FROM public,anon;
REVOKE ALL ON FUNCTION communications.actor_can_read_conversation(uuid) FROM public,anon;
REVOKE ALL ON FUNCTION communications.actor_can_read_template(uuid) FROM public,anon;
GRANT EXECUTE ON FUNCTION crm.actor_can_read_opportunity(uuid) TO authenticated,app_api,app_worker;
GRANT EXECUTE ON FUNCTION communications.actor_can_read_conversation(uuid) TO authenticated,app_api,app_worker;
GRANT EXECUTE ON FUNCTION communications.actor_can_read_template(uuid) TO authenticated,app_api,app_worker;

CREATE OR REPLACE FUNCTION crm.opportunity_worklist_rows()
RETURNS TABLE(
  opportunity_id uuid,opportunity_no text,party_id uuid,business_unit_id uuid,pipeline_version_id uuid,
  current_stage_id uuid,stage_code text,stage_name text,stage_kind text,current_assignment_id uuid,
  assigned_seller_id uuid,assigned_user_id uuid,priority_code text,purchase_intent_code text,
  purchase_intent_date date,budget_amount numeric,currency_code char,primary_product_id uuid,
  latest_activity_at timestamptz,closed_at timestamptz,outcome_code text,created_at timestamptz,updated_at timestamptz
) LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $$
  SELECT o.id,o.opportunity_no,o.party_id,o.business_unit_id,o.pipeline_version_id,o.current_stage_id,
         ps.code,ps.name,ps.stage_kind,o.current_assignment_id,o.assigned_seller_id,sp.user_id,o.priority_code,
         o.purchase_intent_code,o.purchase_intent_date,o.budget_amount,o.currency_code,o.primary_product_id,
         o.latest_activity_at,o.closed_at,o.outcome_code,o.created_at,o.updated_at
  FROM crm.opportunities o
  JOIN crm.pipeline_stages ps ON ps.id=o.current_stage_id
  LEFT JOIN commercial.seller_profiles sp ON sp.id=o.assigned_seller_id
  WHERE crm.actor_can_read_opportunity(o.id)
$$;

CREATE OR REPLACE FUNCTION communications.inbox_rows()
RETURNS TABLE(
  conversation_id uuid,channel_account_id uuid,customer_party_id uuid,business_unit_id uuid,status text,subject text,
  current_owner_user_id uuid,current_owner_membership_id uuid,current_queue_code text,opened_at timestamptz,
  last_message_at timestamptz,closed_at timestamptz,version_no bigint,latest_message_id uuid,
  latest_message_direction text,latest_message_type text,latest_message_body text,latest_message_accepted_at timestamptz
) LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $$
  SELECT c.id,c.channel_account_id,c.customer_party_id,c.business_unit_id,c.status,c.subject,c.current_owner_user_id,
         c.current_owner_membership_id,c.current_queue_code,c.opened_at,c.last_message_at,c.closed_at,c.version_no,
         lm.id,lm.direction,lm.message_type,lm.body_text,lm.accepted_at
  FROM communications.conversations c
  LEFT JOIN LATERAL (
    SELECT m.id,m.direction,m.message_type,m.body_text,m.accepted_at FROM communications.messages m
    WHERE m.conversation_id=c.id ORDER BY m.accepted_at DESC,m.id DESC LIMIT 1
  ) lm ON true
  WHERE communications.actor_can_read_conversation(c.id)
$$;

CREATE OR REPLACE FUNCTION communications.bot_session_status_rows()
RETURNS TABLE(
  bot_session_id uuid,conversation_id uuid,business_unit_id uuid,flow_id uuid,flow_version_id uuid,current_node_id uuid,
  current_node_key text,current_node_type text,status text,started_at timestamptz,last_event_at timestamptz,ended_at timestamptz,
  entry_trigger text,correlation_id uuid,active_handoff_id uuid,active_handoff_status text,active_handoff_target_type text,
  active_handoff_target_user_id uuid,active_handoff_target_queue_code text,active_handoff_target_domain text
) LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $$
  SELECT s.id,s.conversation_id,c.business_unit_id,s.flow_id,s.flow_version_id,s.current_node_id,n.node_key,n.node_type,
         s.status,s.started_at,s.last_event_at,s.ended_at,s.entry_trigger,s.correlation_id,h.id,h.status,h.target_type,
         h.target_user_id,h.target_queue_code,h.target_domain
  FROM communications.bot_sessions s
  JOIN communications.conversations c ON c.id=s.conversation_id
  LEFT JOIN communications.bot_flow_nodes n ON n.id=s.current_node_id
  LEFT JOIN LATERAL (
    SELECT bh.* FROM communications.bot_handoffs bh
    WHERE bh.bot_session_id=s.id AND bh.status='REQUESTED' ORDER BY bh.requested_at DESC LIMIT 1
  ) h ON true
  WHERE communications.actor_can_read_conversation(s.conversation_id)
$$;

CREATE OR REPLACE FUNCTION communications.message_template_catalog_rows()
RETURNS TABLE(
  template_id uuid,business_unit_id uuid,channel_id uuid,code text,purpose_domain text,name text,active boolean,
  template_version_id uuid,version_no integer,version_status text,language_code text,body_template text,
  provider_template_name text,variables_schema_json jsonb,published_at timestamptz
) LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $$
  SELECT t.id,t.business_unit_id,t.channel_id,t.code,t.purpose_domain,t.name,t.active,v.id,v.version_no,v.status,
         v.language_code,v.body_template,v.provider_template_name,v.variables_schema_json,v.published_at
  FROM communications.message_templates t
  LEFT JOIN LATERAL (
    SELECT tv.* FROM communications.message_template_versions tv
    WHERE tv.template_id=t.id AND tv.status IN ('ACTIVE','PUBLISHED') ORDER BY tv.version_no DESC LIMIT 1
  ) v ON true
  WHERE communications.actor_can_read_template(t.id)
$$;

REVOKE ALL ON FUNCTION crm.opportunity_worklist_rows() FROM public,anon;
REVOKE ALL ON FUNCTION communications.inbox_rows() FROM public,anon;
REVOKE ALL ON FUNCTION communications.bot_session_status_rows() FROM public,anon;
REVOKE ALL ON FUNCTION communications.message_template_catalog_rows() FROM public,anon;
GRANT EXECUTE ON FUNCTION crm.opportunity_worklist_rows() TO authenticated,app_api;
GRANT EXECUTE ON FUNCTION communications.inbox_rows() TO authenticated,app_api;
GRANT EXECUTE ON FUNCTION communications.bot_session_status_rows() TO authenticated,app_api;
GRANT EXECUTE ON FUNCTION communications.message_template_catalog_rows() TO authenticated,app_api;

DROP VIEW api.crm_opportunity_worklist_v;
CREATE VIEW api.crm_opportunity_worklist_v WITH (security_invoker=true) AS
SELECT opportunity_id,opportunity_no,party_id,business_unit_id,pipeline_version_id,current_stage_id,
       stage_code,stage_name,stage_kind,current_assignment_id,assigned_seller_id,assigned_user_id,
       priority_code,purchase_intent_code,purchase_intent_date,budget_amount::numeric(18,2) AS budget_amount,
       currency_code::char(3) AS currency_code,primary_product_id,latest_activity_at,closed_at,outcome_code,created_at,updated_at
FROM crm.opportunity_worklist_rows();

DROP VIEW api.communication_inbox_v;
CREATE VIEW api.communication_inbox_v WITH (security_invoker=true) AS SELECT * FROM communications.inbox_rows();
DROP VIEW api.bot_session_status_v;
CREATE VIEW api.bot_session_status_v WITH (security_invoker=true) AS SELECT * FROM communications.bot_session_status_rows();
DROP VIEW api.message_template_catalog_v;
CREATE VIEW api.message_template_catalog_v WITH (security_invoker=true) AS SELECT * FROM communications.message_template_catalog_rows();

REVOKE ALL ON api.crm_opportunity_worklist_v,api.communication_inbox_v,api.bot_session_status_v,api.message_template_catalog_v FROM public,anon;
GRANT SELECT ON api.crm_opportunity_worklist_v,api.communication_inbox_v,api.bot_session_status_v,api.message_template_catalog_v TO authenticated,app_api;

REVOKE EXECUTE ON FUNCTION api.crm_assign_opportunity(uuid,uuid,text,text) FROM public,anon;
REVOKE EXECUTE ON FUNCTION api.crm_advance_opportunity_stage(uuid,uuid,text,text,uuid) FROM public,anon;
REVOKE EXECUTE ON FUNCTION api.communication_send_message(uuid,text,text,uuid,uuid,jsonb) FROM public,anon;
REVOKE EXECUTE ON FUNCTION api.bot_start_session(uuid,text,uuid) FROM public,anon;
REVOKE EXECUTE ON FUNCTION api.bot_advance_session(uuid,uuid,uuid,text,jsonb,jsonb,uuid) FROM public,anon;
REVOKE EXECUTE ON FUNCTION api.bot_request_handoff(uuid,text,uuid,text,text,text,text) FROM public,anon;
REVOKE EXECUTE ON FUNCTION api.bot_accept_handoff(uuid) FROM public,anon;
REVOKE EXECUTE ON FUNCTION api.bot_resume_session(uuid) FROM public,anon;
GRANT EXECUTE ON FUNCTION api.crm_assign_opportunity(uuid,uuid,text,text) TO authenticated;
GRANT EXECUTE ON FUNCTION api.crm_advance_opportunity_stage(uuid,uuid,text,text,uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION api.communication_send_message(uuid,text,text,uuid,uuid,jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION api.bot_start_session(uuid,text,uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION api.bot_advance_session(uuid,uuid,uuid,text,jsonb,jsonb,uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION api.bot_request_handoff(uuid,text,uuid,text,text,text,text) TO authenticated;
GRANT EXECUTE ON FUNCTION api.bot_accept_handoff(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION api.bot_resume_session(uuid) TO authenticated;

INSERT INTO iam.role_permissions(role_id,permission_id,status,granted_at,reason)
SELECT r.id,p.id,'ACTIVE',now(),'ST-9-14 canonical SUPER_ADMIN permission closure'
FROM iam.roles r JOIN iam.permissions p ON upper(p.code) IN
 ('CRM.OPPORTUNITY.ASSIGN','CRM.OPPORTUNITY.STAGE','COMMUNICATION.BOT_OPERATE')
WHERE r.code='SUPER_ADMIN' AND r.status='ACTIVE' AND p.status='ACTIVE'
  AND NOT EXISTS (SELECT 1 FROM iam.role_permissions rp
                  WHERE rp.role_id=r.id AND rp.permission_id=p.id AND rp.status='ACTIVE');

DROP POLICY IF EXISTS cypmbx_crm_opportunity_broadcast_read ON realtime.messages;
CREATE POLICY cypmbx_crm_opportunity_broadcast_read ON realtime.messages FOR SELECT TO authenticated
USING (extension='broadcast'
  AND (SELECT realtime.topic()) ~ '^crm:opportunity:[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
  AND crm.actor_can_read_opportunity(substring((SELECT realtime.topic()) from 17)::uuid));

DROP POLICY IF EXISTS cypmbx_crm_user_broadcast_read ON realtime.messages;
CREATE POLICY cypmbx_crm_user_broadcast_read ON realtime.messages FOR SELECT TO authenticated
USING (extension='broadcast' AND (SELECT realtime.topic())=('crm:user:'||(SELECT auth.uid())::text));

DROP POLICY IF EXISTS cypmbx_communications_conversation_broadcast_read ON realtime.messages;
CREATE POLICY cypmbx_communications_conversation_broadcast_read ON realtime.messages FOR SELECT TO authenticated
USING (extension='broadcast'
  AND (SELECT realtime.topic()) ~ '^communications:conversation:[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
  AND communications.actor_can_read_conversation(substring((SELECT realtime.topic()) from 29)::uuid));

COMMENT ON VIEW api.crm_opportunity_worklist_v IS 'ST-9-14 browser-curated CRM worklist; row scope resolved server-side by IAM.';
COMMENT ON VIEW api.communication_inbox_v IS 'ST-9-14 browser-curated Communications inbox; participant/assignment/IAM scoped.';
COMMENT ON VIEW api.bot_session_status_v IS 'ST-9-14 browser-curated bot status; conversation scope enforced server-side.';
COMMENT ON VIEW api.message_template_catalog_v IS 'ST-9-14 browser-curated template catalog; IAM communication scope enforced server-side.';
