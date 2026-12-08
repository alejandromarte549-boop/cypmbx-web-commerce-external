-- CYPMBX FASE 9 / ST-9-01 — CRM Catalogs / Sources / Tags / Loss Reasons
-- Canonical sources: 14_FASE_2H, 14A_DICCIONARIO_FISICO_CRM_COMMUNICATIONS_BOT, 14B_CONTRATOS_CRM_WHATSAPP_CHATBOT.
-- Scope: private crm schema + sources/tags/loss_reasons only.
-- Deferred by canonical order: pipelines (ST-9-02), opportunities (ST-9-03), activities (ST-9-05), campaigns/attribution (ST-9-06), permissions/seeds (ST-9-13), final RLS/grants/broadcast hardening (ST-9-14).

create schema if not exists crm;

revoke all on schema crm from public, anon, authenticated;
grant usage on schema crm to app_api, app_worker, app_readonly;
grant usage, create on schema crm to app_migrator;

create table crm.sources (
  id uuid primary key default extensions.gen_random_uuid(),
  business_unit_id uuid null references platform.business_units(id) on delete restrict,
  code text not null,
  name text not null,
  platform_code text null,
  active boolean default true
);

create unique index crm_sources_global_code_uq
  on crm.sources(lower(code))
  where business_unit_id is null;

create unique index crm_sources_bu_code_uq
  on crm.sources(business_unit_id, lower(code))
  where business_unit_id is not null;

create index crm_sources_business_unit_active_idx
  on crm.sources(business_unit_id, active);

create table crm.tags (
  id uuid primary key default extensions.gen_random_uuid(),
  business_unit_id uuid not null references platform.business_units(id) on delete restrict,
  code text not null,
  name text not null,
  active boolean not null default true
);

create unique index crm_tags_bu_code_uq
  on crm.tags(business_unit_id, lower(code));

create index crm_tags_business_unit_active_idx
  on crm.tags(business_unit_id, active);

create table crm.loss_reasons (
  id uuid primary key default extensions.gen_random_uuid(),
  business_unit_id uuid not null references platform.business_units(id) on delete restrict,
  code text not null,
  name text not null,
  requires_explanation boolean not null default false,
  active boolean not null default true
);

create unique index crm_loss_reasons_bu_code_uq
  on crm.loss_reasons(business_unit_id, lower(code));

create index crm_loss_reasons_business_unit_active_idx
  on crm.loss_reasons(business_unit_id, active);

alter table crm.sources enable row level security;
alter table crm.tags enable row level security;
alter table crm.loss_reasons enable row level security;

revoke all on all tables in schema crm from public, anon, authenticated;
revoke all on all sequences in schema crm from public, anon, authenticated;

grant select on crm.sources, crm.tags, crm.loss_reasons to app_readonly;
grant select, insert, update on crm.sources, crm.tags, crm.loss_reasons to app_api, app_worker;

alter default privileges in schema crm revoke all on tables from public, anon, authenticated;
alter default privileges in schema crm revoke all on sequences from public, anon, authenticated;
alter default privileges in schema crm revoke execute on functions from public, anon, authenticated;
