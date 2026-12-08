-- CYPMBX FASE 9 / ST-9-04 — Assignment Pools / Policies / Runs / Seller Affinity
-- Canonical sources: 14_FASE_2H, 14A_DICCIONARIO_FISICO_CRM_COMMUNICATIONS_BOT, 14B_CONTRATOS_CRM_WHATSAPP_CHATBOT.
-- Scope: assignment persistence/configuration/history only. Commands/API/workers remain deferred to ST-9-12/ST-9-15.

create table crm.assignment_pools (
  id uuid primary key default extensions.gen_random_uuid(),
  business_unit_id uuid not null references platform.business_units(id) on delete restrict,
  code text not null,
  name text not null,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint crm_assignment_pools_bu_code_uq unique (business_unit_id, code)
);

create table crm.assignment_pool_members (
  id uuid primary key default extensions.gen_random_uuid(),
  pool_id uuid not null references crm.assignment_pools(id) on delete restrict,
  seller_profile_id uuid not null references commercial.seller_profiles(id) on delete restrict,
  weight numeric(8,4) not null default 1 check (weight > 0),
  manual_availability_override text null,
  active boolean not null default true,
  valid_from timestamptz not null,
  valid_until timestamptz null,
  constraint crm_assignment_pool_members_uq unique (pool_id, seller_profile_id, valid_from)
);

create index crm_assignment_pool_members_active_idx
  on crm.assignment_pool_members(pool_id, seller_profile_id)
  where active and valid_until is null;

create table crm.assignment_policy_versions (
  id uuid primary key default extensions.gen_random_uuid(),
  pool_id uuid not null references crm.assignment_pools(id) on delete restrict,
  version_no integer not null,
  status text not null,
  strategy_code text not null default 'ROUND_ROBIN',
  max_active_opportunities integer null check (max_active_opportunities > 0),
  use_seller_affinity boolean not null default true,
  exclude_outside_schedule boolean not null default true,
  exclude_leave boolean not null default true,
  exclude_suspended boolean not null default true,
  exclude_over_capacity boolean not null default true,
  config_json jsonb not null default '{}'::jsonb,
  valid_from timestamptz null,
  approved_by uuid null references iam.users(id) on delete restrict,
  published_at timestamptz null,
  constraint crm_assignment_policy_versions_uq unique (pool_id, version_no)
);

create table crm.assignment_runs (
  id uuid primary key default extensions.gen_random_uuid(),
  opportunity_id uuid not null references crm.opportunities(id) on delete restrict,
  pool_id uuid not null references crm.assignment_pools(id) on delete restrict,
  policy_version_id uuid not null references crm.assignment_policy_versions(id) on delete restrict,
  trigger_code text not null,
  idempotency_key text not null unique,
  status text not null check (status in ('STARTED','ASSIGNED','NO_ELIGIBLE','CANCELLED','FAILED')),
  selected_seller_id uuid null references commercial.seller_profiles(id) on delete restrict,
  started_at timestamptz not null,
  completed_at timestamptz null,
  correlation_id uuid null
);

create index crm_assignment_runs_opp_started_idx
  on crm.assignment_runs(opportunity_id, started_at desc);

create table crm.assignment_run_candidates (
  id uuid primary key default extensions.gen_random_uuid(),
  assignment_run_id uuid not null references crm.assignment_runs(id) on delete restrict,
  seller_profile_id uuid not null references commercial.seller_profiles(id) on delete restrict,
  candidate_order integer not null,
  eligible boolean not null,
  exclusion_codes text[] not null default '{}'::text[],
  active_workload numeric(12,4) null,
  affinity_score numeric(8,4) null,
  availability_snapshot jsonb not null default '{}'::jsonb,
  selected boolean not null default false,
  constraint crm_assignment_run_candidates_uq unique (assignment_run_id, seller_profile_id)
);

create index crm_assignment_run_candidates_run_order_idx
  on crm.assignment_run_candidates(assignment_run_id, candidate_order);

create table crm.opportunity_assignments (
  id uuid primary key default extensions.gen_random_uuid(),
  opportunity_id uuid not null references crm.opportunities(id) on delete restrict,
  seller_profile_id uuid not null references commercial.seller_profiles(id) on delete restrict,
  assignment_run_id uuid null references crm.assignment_runs(id) on delete restrict,
  assigned_by_user_id uuid null references iam.users(id) on delete restrict,
  assignment_type text not null
    check (assignment_type in ('ROUND_ROBIN','AFFINITY','MANUAL','LEADER_OVERRIDE','RECOVERY')),
  reason_code text null,
  reason_text text null,
  started_at timestamptz not null,
  ended_at timestamptz null,
  ended_by_user_id uuid null references iam.users(id) on delete restrict,
  constraint crm_opportunity_assignments_end_ck check (ended_at is null or ended_at >= started_at)
);

create unique index crm_opportunity_assignments_one_active_uq
  on crm.opportunity_assignments(opportunity_id)
  where ended_at is null;
create index crm_opportunity_assignments_seller_started_idx
  on crm.opportunity_assignments(seller_profile_id, started_at);
create index crm_opportunity_assignments_opp_started_idx
  on crm.opportunity_assignments(opportunity_id, started_at desc);

alter table crm.opportunities
  add constraint crm_opportunities_current_assignment_fk
  foreign key (current_assignment_id)
  references crm.opportunity_assignments(id)
  on delete restrict;

create table crm.party_seller_affinities (
  id uuid primary key default extensions.gen_random_uuid(),
  party_id uuid not null references customer.parties(id) on delete restrict,
  business_unit_id uuid not null references platform.business_units(id) on delete restrict,
  seller_profile_id uuid not null references commercial.seller_profiles(id) on delete restrict,
  source_type text not null,
  strength smallint not null default 100 check (strength between 0 and 100),
  valid_from timestamptz not null,
  valid_until timestamptz null,
  last_success_at timestamptz null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index crm_party_seller_affinities_party_bu_valid_idx
  on crm.party_seller_affinities(party_id, business_unit_id, valid_until);

alter table crm.assignment_pools enable row level security;
alter table crm.assignment_pool_members enable row level security;
alter table crm.assignment_policy_versions enable row level security;
alter table crm.assignment_runs enable row level security;
alter table crm.assignment_run_candidates enable row level security;
alter table crm.opportunity_assignments enable row level security;
alter table crm.party_seller_affinities enable row level security;

revoke all on crm.assignment_pools, crm.assignment_pool_members, crm.assignment_policy_versions,
  crm.assignment_runs, crm.assignment_run_candidates, crm.opportunity_assignments,
  crm.party_seller_affinities from public, anon, authenticated;

grant select on crm.assignment_pools, crm.assignment_pool_members, crm.assignment_policy_versions,
  crm.assignment_runs, crm.assignment_run_candidates, crm.opportunity_assignments,
  crm.party_seller_affinities to app_readonly;

grant select, insert, update on crm.assignment_pools, crm.assignment_pool_members,
  crm.assignment_policy_versions, crm.assignment_runs, crm.assignment_run_candidates,
  crm.opportunity_assignments, crm.party_seller_affinities to app_api, app_worker;
