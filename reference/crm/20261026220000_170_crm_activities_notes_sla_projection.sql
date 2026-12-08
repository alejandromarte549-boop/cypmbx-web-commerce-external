-- CYPMBX FASE 9 / ST-9-05 — Activities / Notes / SLA Projection
-- Canonical sources: 14_FASE_2H, 14A_DICCIONARIO_FISICO_CRM_COMMUNICATIONS_BOT, 14B_CONTRATOS_CRM_WHATSAPP_CHATBOT.
-- Scope: persistence/configuration/projection only. Commands/API remain ST-9-12; permissions/seeds ST-9-13; final RLS/grants ST-9-14; SLA workers/automation ST-9-15.
-- No business SLA thresholds are seeded or hardcoded in this unit.

create table crm.activity_types (
  id uuid primary key default extensions.gen_random_uuid(),
  business_unit_id uuid null references platform.business_units(id) on delete restrict,
  code text not null,
  name text not null,
  active boolean not null default true,
  config_json jsonb default '{}'::jsonb
);

create unique index crm_activity_types_global_code_uq
  on crm.activity_types(lower(code))
  where business_unit_id is null;

create unique index crm_activity_types_bu_code_uq
  on crm.activity_types(business_unit_id, lower(code))
  where business_unit_id is not null;

create table crm.activities (
  id uuid primary key default extensions.gen_random_uuid(),
  party_id uuid not null references customer.parties(id) on delete restrict,
  opportunity_id uuid null references crm.opportunities(id) on delete restrict,
  activity_type_id uuid not null references crm.activity_types(id) on delete restrict,
  actor_user_id uuid null references iam.users(id) on delete restrict,
  seller_profile_id uuid null references commercial.seller_profiles(id) on delete restrict,
  conversation_id uuid null references communications.conversations(id) on delete restrict,
  source_entity_domain text null,
  source_entity_type text null,
  source_entity_id uuid null,
  result_code text null,
  notes text null,
  occurred_at timestamptz not null,
  created_at timestamptz not null default now()
);

create index crm_activities_opportunity_occurred_idx
  on crm.activities(opportunity_id, occurred_at desc);
create index crm_activities_party_occurred_idx
  on crm.activities(party_id, occurred_at desc);

create or replace function crm.reject_activity_delete()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'CRM_ACTIVITY_DELETE_FORBIDDEN';
end;
$$;

create trigger crm_activities_no_delete_trg
before delete on crm.activities
for each row execute function crm.reject_activity_delete();

create table crm.notes (
  id uuid primary key default extensions.gen_random_uuid(),
  party_id uuid null references customer.parties(id) on delete restrict,
  opportunity_id uuid null references crm.opportunities(id) on delete restrict,
  created_by uuid not null references iam.users(id) on delete restrict,
  visibility_scope text not null
    check (visibility_scope in ('OWNER','TEAM','MANAGEMENT','DOMAIN_INTERNAL')),
  body text not null,
  created_at timestamptz not null default now(),
  supersedes_note_id uuid null references crm.notes(id) on delete restrict,
  constraint crm_notes_subject_ck check (party_id is not null or opportunity_id is not null)
);

create index crm_notes_party_created_idx on crm.notes(party_id, created_at desc);
create index crm_notes_opportunity_created_idx on crm.notes(opportunity_id, created_at desc);

create table crm.sla_policy_versions (
  id uuid primary key default extensions.gen_random_uuid(),
  business_unit_id uuid not null references platform.business_units(id) on delete restrict,
  version_no integer not null,
  status text not null,
  pipeline_version_id uuid null references crm.pipeline_versions(id) on delete restrict,
  priority_code text null,
  new_lead_alert_minutes integer null,
  new_lead_escalate_minutes integer null,
  inactive_alert_minutes integer null,
  inactive_escalate_minutes integer null,
  stage_stale_minutes integer null,
  config_json jsonb not null default '{}'::jsonb,
  approved_by uuid null references iam.users(id) on delete restrict,
  published_at timestamptz null,
  constraint crm_sla_policy_versions_bu_version_uq unique (business_unit_id, version_no),
  constraint crm_sla_new_lead_alert_nonnegative_ck check (new_lead_alert_minutes is null or new_lead_alert_minutes >= 0),
  constraint crm_sla_new_lead_escalate_nonnegative_ck check (new_lead_escalate_minutes is null or new_lead_escalate_minutes >= 0),
  constraint crm_sla_inactive_alert_nonnegative_ck check (inactive_alert_minutes is null or inactive_alert_minutes >= 0),
  constraint crm_sla_inactive_escalate_nonnegative_ck check (inactive_escalate_minutes is null or inactive_escalate_minutes >= 0),
  constraint crm_sla_stage_stale_nonnegative_ck check (stage_stale_minutes is null or stage_stale_minutes >= 0)
);

create table crm.opportunity_sla_state (
  opportunity_id uuid primary key references crm.opportunities(id) on delete restrict,
  next_action_task_id uuid null references tasks.tasks(id) on delete restrict,
  next_action_due_at timestamptz null,
  last_human_response_at timestamptz null,
  first_human_response_at timestamptz null,
  current_breach_code text null,
  breached_at timestamptz null,
  policy_version_id uuid null references crm.sla_policy_versions(id) on delete restrict,
  computed_at timestamptz not null
);

create index crm_opportunity_sla_state_due_idx
  on crm.opportunity_sla_state(next_action_due_at);
create index crm_opportunity_sla_state_breach_idx
  on crm.opportunity_sla_state(current_breach_code, breached_at)
  where current_breach_code is not null;

alter table crm.activity_types enable row level security;
alter table crm.activities enable row level security;
alter table crm.notes enable row level security;
alter table crm.sla_policy_versions enable row level security;
alter table crm.opportunity_sla_state enable row level security;

revoke all on crm.activity_types, crm.activities, crm.notes, crm.sla_policy_versions,
  crm.opportunity_sla_state from public, anon, authenticated;

revoke all on crm.opportunity_sla_state from app_api;

grant select on crm.activity_types, crm.activities, crm.notes, crm.sla_policy_versions,
  crm.opportunity_sla_state to app_readonly;

grant select, insert, update on crm.activity_types, crm.activities, crm.notes,
  crm.sla_policy_versions to app_api, app_worker;
grant select on crm.opportunity_sla_state to app_api;
grant select, insert, update on crm.opportunity_sla_state to app_worker;
