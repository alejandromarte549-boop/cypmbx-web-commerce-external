-- CYPMBX FASE 9 / ST-9-02 — Pipeline Definitions / Versions / Stages / Transitions
-- Canonical sources: 14_FASE_2H, 14A_DICCIONARIO_FISICO_CRM_COMMUNICATIONS_BOT, 14B_CONTRATOS_CRM_WHATSAPP_CHATBOT.
-- Scope: pipeline configuration/versioning only.
-- Deferred by canonical order: prospects/opportunities/history/interests (ST-9-03), assignment (ST-9-04), activities/SLA (ST-9-05), attribution/recovery (ST-9-06), API commands/views (ST-9-12), permissions/seeds (ST-9-13), final RLS/grants/broadcast hardening (ST-9-14).

create table crm.pipeline_definitions (
  id uuid primary key default extensions.gen_random_uuid(),
  business_unit_id uuid not null references platform.business_units(id) on delete restrict,
  code text not null,
  name text not null,
  active boolean not null default true,
  created_by uuid null references iam.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index crm_pipeline_definitions_bu_code_uq
  on crm.pipeline_definitions(business_unit_id, lower(code));

create index crm_pipeline_definitions_bu_active_idx
  on crm.pipeline_definitions(business_unit_id, active);

create table crm.pipeline_versions (
  id uuid primary key default extensions.gen_random_uuid(),
  pipeline_id uuid not null references crm.pipeline_definitions(id) on delete restrict,
  version_no integer not null check (version_no > 0),
  status text not null check (status in ('DRAFT','IN_REVIEW','APPROVED','PUBLISHED','RETIRED')),
  valid_from timestamptz null,
  published_at timestamptz null,
  published_by uuid null references iam.users(id) on delete restrict,
  supersedes_version_id uuid null,
  config_hash text not null,
  created_by uuid not null references iam.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  constraint crm_pipeline_versions_pipeline_version_uq unique (pipeline_id, version_no),
  constraint crm_pipeline_versions_pipeline_id_id_uq unique (pipeline_id, id),
  constraint crm_pipeline_versions_not_self_supersede_ck check (supersedes_version_id is null or supersedes_version_id <> id),
  constraint crm_pipeline_versions_supersedes_fk
    foreign key (pipeline_id, supersedes_version_id)
    references crm.pipeline_versions(pipeline_id, id)
    on delete restrict
);

create unique index crm_pipeline_versions_current_published_uq
  on crm.pipeline_versions(pipeline_id)
  where status = 'PUBLISHED';

create index crm_pipeline_versions_pipeline_status_idx
  on crm.pipeline_versions(pipeline_id, status, version_no desc);

create table crm.pipeline_stages (
  id uuid primary key default extensions.gen_random_uuid(),
  pipeline_version_id uuid not null references crm.pipeline_versions(id) on delete restrict,
  code text not null,
  name text not null,
  position integer not null,
  stage_kind text not null default 'ACTIVE'
    check (stage_kind in ('ACTIVE','WON','LOST','REACTIVATED','FOLLOW_UP')),
  requires_next_action boolean not null default false,
  requires_product boolean not null default false,
  requires_quotation boolean not null default false,
  requires_loss_reason boolean not null default false,
  requires_sales_link boolean not null default false,
  config_json jsonb not null default '{}'::jsonb,
  constraint crm_pipeline_stages_version_position_uq unique (pipeline_version_id, position),
  constraint crm_pipeline_stages_version_id_uq unique (pipeline_version_id, id)
);

create unique index crm_pipeline_stages_version_code_uq
  on crm.pipeline_stages(pipeline_version_id, lower(code));

create index crm_pipeline_stages_version_kind_idx
  on crm.pipeline_stages(pipeline_version_id, stage_kind, position);

create table crm.stage_transitions (
  id uuid primary key default extensions.gen_random_uuid(),
  pipeline_version_id uuid not null references crm.pipeline_versions(id) on delete restrict,
  from_stage_id uuid not null,
  to_stage_id uuid not null,
  active boolean not null default true,
  required_permission_code text null,
  guard_code text null,
  leader_override_allowed boolean not null default false,
  config_json jsonb not null default '{}'::jsonb,
  constraint crm_stage_transitions_not_self_ck check (from_stage_id <> to_stage_id),
  constraint crm_stage_transitions_version_from_fk
    foreign key (pipeline_version_id, from_stage_id)
    references crm.pipeline_stages(pipeline_version_id, id)
    on delete restrict,
  constraint crm_stage_transitions_version_to_fk
    foreign key (pipeline_version_id, to_stage_id)
    references crm.pipeline_stages(pipeline_version_id, id)
    on delete restrict,
  constraint crm_stage_transitions_version_edge_uq
    unique (pipeline_version_id, from_stage_id, to_stage_id)
);

create index crm_stage_transitions_version_from_active_idx
  on crm.stage_transitions(pipeline_version_id, from_stage_id, active);

create index crm_stage_transitions_version_to_idx
  on crm.stage_transitions(pipeline_version_id, to_stage_id);

create or replace function crm.guard_pipeline_version_mutation()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'DELETE' then
    if old.status in ('PUBLISHED','RETIRED') then
      raise exception 'CRM_PIPELINE_VERSION_IMMUTABLE';
    end if;
    return old;
  end if;

  if old.status in ('PUBLISHED','RETIRED') then
    if old.status = 'PUBLISHED'
       and new.status = 'RETIRED'
       and new.id is not distinct from old.id
       and new.pipeline_id is not distinct from old.pipeline_id
       and new.version_no is not distinct from old.version_no
       and new.valid_from is not distinct from old.valid_from
       and new.published_at is not distinct from old.published_at
       and new.published_by is not distinct from old.published_by
       and new.supersedes_version_id is not distinct from old.supersedes_version_id
       and new.config_hash is not distinct from old.config_hash
       and new.created_by is not distinct from old.created_by
       and new.created_at is not distinct from old.created_at then
      return new;
    end if;

    raise exception 'CRM_PIPELINE_VERSION_IMMUTABLE';
  end if;

  return new;
end;
$$;

create trigger crm_pipeline_versions_immutable_trg
before update or delete on crm.pipeline_versions
for each row execute function crm.guard_pipeline_version_mutation();

create or replace function crm.guard_pipeline_child_mutation()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_old_status text;
  v_new_status text;
begin
  if tg_op in ('UPDATE','DELETE') then
    select pv.status
      into v_old_status
      from crm.pipeline_versions pv
     where pv.id = old.pipeline_version_id;

    if v_old_status in ('PUBLISHED','RETIRED') then
      raise exception 'CRM_PIPELINE_CONFIGURATION_IMMUTABLE';
    end if;
  end if;

  if tg_op in ('INSERT','UPDATE') then
    select pv.status
      into v_new_status
      from crm.pipeline_versions pv
     where pv.id = new.pipeline_version_id;

    if v_new_status in ('PUBLISHED','RETIRED') then
      raise exception 'CRM_PIPELINE_CONFIGURATION_IMMUTABLE';
    end if;
  end if;

  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;

create trigger crm_pipeline_stages_immutable_trg
before insert or update or delete on crm.pipeline_stages
for each row execute function crm.guard_pipeline_child_mutation();

create trigger crm_stage_transitions_immutable_trg
before insert or update or delete on crm.stage_transitions
for each row execute function crm.guard_pipeline_child_mutation();

alter table crm.pipeline_definitions enable row level security;
alter table crm.pipeline_versions enable row level security;
alter table crm.pipeline_stages enable row level security;
alter table crm.stage_transitions enable row level security;

revoke all on crm.pipeline_definitions, crm.pipeline_versions, crm.pipeline_stages, crm.stage_transitions from public, anon, authenticated;

grant select on crm.pipeline_definitions, crm.pipeline_versions, crm.pipeline_stages, crm.stage_transitions to app_readonly;
grant select, insert, update on crm.pipeline_definitions, crm.pipeline_versions, crm.pipeline_stages, crm.stage_transitions to app_api, app_worker;
