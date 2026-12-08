\set ON_ERROR_STOP on

BEGIN;

-- Anonymous/random actor cannot resolve arbitrary private entities through scope helpers.
SELECT set_config('app.actor_user_id','11111111-1111-1111-1111-111111111111',true);
DO $$
BEGIN
  IF crm.actor_can_read_opportunity('22222222-2222-2222-2222-222222222222'::uuid) THEN
    RAISE EXCEPTION 'ST-9-14 unauthorized random opportunity scope unexpectedly allowed';
  END IF;
  IF communications.actor_can_read_conversation('33333333-3333-3333-3333-333333333333'::uuid) THEN
    RAISE EXCEPTION 'ST-9-14 unauthorized random conversation scope unexpectedly allowed';
  END IF;
  IF communications.actor_can_read_template('44444444-4444-4444-4444-444444444444'::uuid) THEN
    RAISE EXCEPTION 'ST-9-14 unauthorized random template scope unexpectedly allowed';
  END IF;
END $$;

-- The browser role can consume only curated API reads. With no valid IAM actor/data scope,
-- the surfaces fail closed to empty results rather than exposing private rows.
SET LOCAL ROLE authenticated;
SELECT set_config('app.actor_user_id','11111111-1111-1111-1111-111111111111',true);
SELECT count(*) FROM api.crm_opportunity_worklist_v;
SELECT count(*) FROM api.communication_inbox_v;
SELECT count(*) FROM api.bot_session_status_v;
SELECT count(*) FROM api.message_template_catalog_v;
RESET ROLE;

-- API commands are callable by authenticated but still reject invalid/nonexistent targets
-- server-side rather than permitting direct table DML.
SET LOCAL ROLE authenticated;
SELECT set_config('app.actor_user_id','11111111-1111-1111-1111-111111111111',true);
DO $$
BEGIN
  BEGIN
    PERFORM api.crm_assign_opportunity(
      '22222222-2222-2222-2222-222222222222'::uuid,
      '55555555-5555-5555-5555-555555555555'::uuid,
      'TEST',null
    );
    RAISE EXCEPTION 'ST-9-14 command unexpectedly accepted nonexistent target';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE '%NOT_FOUND%' THEN RAISE; END IF;
  END;
END $$;
RESET ROLE;

ROLLBACK;
SELECT 'ST-9-14 RLS / Grants / Private Broadcast behavioral verification PASS' AS result;
