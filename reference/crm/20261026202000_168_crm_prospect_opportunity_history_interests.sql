-- CYPMBX FASE 9 / ST-9-03 — Prospect / Opportunity / History / Interests
-- Canonical sources: 14_FASE_2H, 14A_DICCIONARIO_FISICO_CRM_COMMUNICATIONS_BOT, 14B_CONTRATOS_CRM_WHATSAPP_CHATBOT.
-- Scope: CRM prospect context + opportunity aggregate persistence only.
-- Deferred by canonical order: assignment/affinity (ST-9-04), activities/SLA (ST-9-05), attribution/campaigns/recovery (ST-9-06), Sales source-reference integration (ST-9-11), API commands/views (ST-9-12), permissions/seeds (ST-9-13), final RLS/grants/broadcast hardening (ST-9-14).

create table crm.prospect_profiles (
  id uuid primary key default extensions.gen_random_uuid(),
  party_id uuid not null references customer.parties(id) on delete restrict,
  business_unit_id uuid not null references platform.business_units(id) on delete restrict,
  status text not null default 'PROSPECT'
    check (status in ('PROSPECT','ACTIVE_CUSTOMER_CONTEXT','INACTIVE')),
  first_seen_at timestamptz not null,
  first_channel_account_id uuid null references communications.channel_accounts(id) on delete restrict,
  first_source_id uuid null references crm.sources(id) on delete restrict,
  first_campaign_id uuid null,
  customer_profile_activated_at timestamptz null,
  customer_profile_id uuid null references customer.customer_profiles(id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint crm_prospect_profiles_party_bu_uq unique (party_id, business_unit_id)
);

create index crm_prospect_profiles_bu_status_first_seen_idx
  on crm.prospect_profiles(business_unit_id, status, first_seen_at);

comment on column crm.prospect_profiles.first_campaign_id is
  'Canonical future FK to crm.campaigns; intentionally deferred until ST-9-06 materializes campaigns.';

create table crm.opportunities (
  id uuid primary key default extensions.gen_random_uuid(),
  opportunity_no text not null unique,
  party_id uuid not null references customer.parties(id) on delete restrict,
  prospect_profile_id uuid null references crm.prospect_profiles(id) on delete restrict,
  business_unit_id uuid not null references platform.business_units(id) on delete restrict,
  pipeline_version_id uuid not null references crm.pipeline_versions(id) on delete restrict,
  current_stage_id uuid not null,
  current_assignment_id uuid null,
  assigned_seller_id uuid null references commercial.seller_profiles(id) on delete restrict,
  priority_code text not null default 'MEDIUM'
    check (priority_code in ('HIGH','MEDIUM','LOW')),
  purchase_intent_code text null,
  purchase_intent_date date null,
  budget_amount numeric(18,2) null check (budget_amount >= 0),
  currency_code char(3) null references platform.currencies(code) on delete restrict,
  payment_preference_code text null,
  primary_product_id uuid null references inventory.products(id) on delete restrict,
  latest_activity_at timestamptz null,
  closed_at timestamptz null,
  outcome_code text null,
  created_by uuid null references iam.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint crm_opportunities_id_pipeline_version_uq unique (id, pipeline_version_id),
  constraint crm_opportunities_pipeline_stage_fk
    foreign key (pipeline_version_id, current_stage_id)
    references crm.pipeline_stages(pipeline_version_id, id)
    on delete restrict
);

comment on column crm.opportunities.current_assignment_id is
  'Canonical future FK to crm.opportunity_assignments; intentionally deferred until ST-9-04.';

create index crm_opportunities_bu_stage_seller_idx
  on crm.opportunities(business_unit_id, current_stage_id, assigned_seller_id);
create index crm_opportunities_party_idx
  on crm.opportunities(party_id);
create index crm_opportunities_latest_activity_idx
  on crm.opportunities(latest_activity_at);
create index crm_opportunities_closed_at_idx
  on crm.opportunities(closed_at);

create table crm.opportunity_stage_history (
  id uuid primary key default extensions.gen_random_uuid(),
  opportunity_id uuid not null,
  from_stage_id uuid null,
  to_stage_id uuid not null,
  pipeline_version_id uuid not null references crm.pipeline_versions(id) on delete restrict,
  actor_user_id uuid null references iam.users(id) on delete restrict,
  source_type text not null,
  reason_code text null,
  reason_text text null,
  occurred_at timestamptz not null,
  correlation_id uuid null,
  constraint crm_opportunity_stage_history_opportunity_pipeline_fk
    foreign key (opportunity_id, pipeline_version_id)
    references crm.opportunities(id, pipeline_version_id)
    on delete restrict,
  constraint crm_opportunity_stage_history_from_stage_fk
    foreign key (pipeline_version_id, from_stage_id)
    references crm.pipeline_stages(pipeline_version_id, id)
    on delete restrict,
  constraint crm_opportunity_stage_history_to_stage_fk
    foreign key (pipeline_version_id, to_stage_id)
    references crm.pipeline_stages(pipeline_version_id, id)
    on delete restrict
);

create index crm_opportunity_stage_history_opp_occurred_idx
  on crm.opportunity_stage_history(opportunity_id, occurred_at desc);

create table crm.opportunity_interests (
  id uuid primary key default extensions.gen_random_uuid(),
  opportunity_id uuid not null references crm.opportunities(id) on delete restrict,
  product_id uuid null references inventory.products(id) on delete restrict,
  category_id uuid null references inventory.product_categories(id) on delete restrict,
  interest_type text not null
    check (interest_type in ('CONSULTED','PRESENTED','SELECTED')),
  quantity numeric(14,4) null check (quantity > 0),
  priority smallint null,
  notes text null,
  created_at timestamptz not null default now(),
  constraint crm_opportunity_interests_subject_ck
    check (product_id is not null or category_id is not null)
);

create index crm_opportunity_interests_opp_type_idx
  on crm.opportunity_interests(opportunity_id, interest_type);

create or replace function crm.reject_opportunity_stage_history_mutation()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'CRM_OPPORTUNITY_STAGE_HISTORY_APPEND_ONLY';
end;
$$;

create trigger crm_opportunity_stage_history_append_only_trg
before update or delete on crm.opportunity_stage_history
for each row execute function crm.reject_opportunity_stage_history_mutation();

alter table crm.prospect_profiles enable row level security;
alter table crm.opportunities enable row level security;
alter table crm.opportunity_stage_history enable row level security;
alter table crm.opportunity_interests enable row level security;

revoke all on crm.prospect_profiles, crm.opportunities, crm.opportunity_stage_history, crm.opportunity_interests from public, anon, authenticated;

grant select on crm.prospect_profiles, crm.opportunities, crm.opportunity_stage_history, crm.opportunity_interests to app_readonly;
grant select, insert, update on crm.prospect_profiles, crm.opportunities, crm.opportunity_interests to app_api, app_worker;
grant select, insert on crm.opportunity_stage_history to app_api, app_worker;
