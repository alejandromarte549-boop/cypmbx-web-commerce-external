-- CYPMBX FASE 9 / ST-9-06 — Attribution / Future Needs / Recovery
-- Canonical sources: 14_FASE_2H, 14A_DICCIONARIO_FISICO_CRM_COMMUNICATIONS_BOT, 14B_CONTRATOS_CRM_WHATSAPP_CHATBOT.
-- Scope: persistence only for opportunity closure history, campaigns/attribution, future needs, post-sale policies and recovery.
-- Commands/API remain ST-9-12; permissions/seeds ST-9-13; final RLS/grants ST-9-14; workers/event consumers/full acceptance ST-9-15.
-- No campaign/ad identifiers, post-sale timings, recovery statuses or business policy values are invented or seeded here.

create table crm.opportunity_closures (
  id uuid primary key default extensions.gen_random_uuid(),
  opportunity_id uuid not null references crm.opportunities(id) on delete restrict,
  closure_type text not null check (closure_type in ('WON','LOST','CANCELLED')),
  loss_reason_id uuid null references crm.loss_reasons(id) on delete restrict,
  explanation text null,
  sales_order_id uuid null references sales.sales_orders(id) on delete restrict,
  closed_by uuid not null references iam.users(id) on delete restrict,
  closed_at timestamptz not null,
  superseded_by_closure_id uuid null references crm.opportunity_closures(id) on delete restrict,
  constraint crm_opportunity_closures_lost_reason_ck
    check (closure_type <> 'LOST' or loss_reason_id is not null),
  constraint crm_opportunity_closures_no_self_supersession_ck
    check (superseded_by_closure_id is null or superseded_by_closure_id <> id)
);

create index crm_opportunity_closures_opp_closed_idx
  on crm.opportunity_closures(opportunity_id, closed_at desc);
create index crm_opportunity_closures_loss_reason_idx
  on crm.opportunity_closures(loss_reason_id)
  where loss_reason_id is not null;

create or replace function crm.guard_opportunity_closure_history()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'CRM_OPPORTUNITY_CLOSURE_DELETE_FORBIDDEN';
  end if;

  if old.superseded_by_closure_id is null
     and new.superseded_by_closure_id is not null
     and new.id = old.id
     and new.opportunity_id = old.opportunity_id
     and new.closure_type = old.closure_type
     and new.loss_reason_id is not distinct from old.loss_reason_id
     and new.explanation is not distinct from old.explanation
     and new.sales_order_id is not distinct from old.sales_order_id
     and new.closed_by = old.closed_by
     and new.closed_at = old.closed_at then
    if not exists (
      select 1
      from crm.opportunity_closures c
      where c.id = new.superseded_by_closure_id
        and c.opportunity_id = old.opportunity_id
    ) then
      raise exception 'CRM_OPPORTUNITY_CLOSURE_SUPERSESSION_SCOPE_INVALID';
    end if;
    return new;
  end if;

  raise exception 'CRM_OPPORTUNITY_CLOSURE_APPEND_ONLY';
end;
$$;

create trigger crm_opportunity_closures_history_guard_trg
before update or delete on crm.opportunity_closures
for each row execute function crm.guard_opportunity_closure_history();

create table crm.campaigns (
  id uuid primary key default extensions.gen_random_uuid(),
  business_unit_id uuid not null references platform.business_units(id) on delete restrict,
  source_id uuid null references crm.sources(id) on delete restrict,
  code text not null,
  name text not null,
  external_campaign_id text null,
  starts_at timestamptz null,
  ends_at timestamptz null,
  active boolean not null default true,
  constraint crm_campaigns_bu_code_uq unique (business_unit_id, code)
);

create index crm_campaigns_external_campaign_idx
  on crm.campaigns(external_campaign_id)
  where external_campaign_id is not null;

alter table crm.prospect_profiles
  add constraint crm_prospect_profiles_first_campaign_fk
  foreign key (first_campaign_id) references crm.campaigns(id) on delete restrict;

create table crm.attribution_touches (
  id uuid primary key default extensions.gen_random_uuid(),
  party_id uuid not null references customer.parties(id) on delete restrict,
  opportunity_id uuid null references crm.opportunities(id) on delete restrict,
  source_id uuid null references crm.sources(id) on delete restrict,
  campaign_id uuid null references crm.campaigns(id) on delete restrict,
  platform_code text null,
  external_adset_id text null,
  external_ad_id text null,
  advertised_product_id uuid null references inventory.products(id) on delete restrict,
  external_reference text null,
  utm_source text null,
  utm_medium text null,
  utm_campaign text null,
  utm_content text null,
  utm_term text null,
  provider_metadata jsonb not null default '{}'::jsonb,
  is_manual boolean not null default false,
  captured_by uuid null references iam.users(id) on delete restrict,
  occurred_at timestamptz not null
);

create index crm_attribution_touches_party_occurred_idx
  on crm.attribution_touches(party_id, occurred_at desc);
create index crm_attribution_touches_opportunity_idx
  on crm.attribution_touches(opportunity_id)
  where opportunity_id is not null;
create index crm_attribution_touches_campaign_idx
  on crm.attribution_touches(campaign_id)
  where campaign_id is not null;

create or replace function crm.reject_attribution_touch_delete()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'CRM_ATTRIBUTION_TOUCH_DELETE_FORBIDDEN';
end;
$$;

create trigger crm_attribution_touches_no_delete_trg
before delete on crm.attribution_touches
for each row execute function crm.reject_attribution_touch_delete();

create table crm.future_needs (
  id uuid primary key default extensions.gen_random_uuid(),
  party_id uuid not null references customer.parties(id) on delete restrict,
  source_opportunity_id uuid null references crm.opportunities(id) on delete restrict,
  category_id uuid null references inventory.product_categories(id) on delete restrict,
  product_id uuid null references inventory.products(id) on delete restrict,
  budget_amount numeric(18,2) null check (budget_amount is null or budget_amount >= 0),
  currency_code char(3) null references platform.currencies(code) on delete restrict,
  horizon_code text null,
  target_date date null,
  priority_code text null,
  notes text null,
  status text not null default 'OPEN',
  created_by uuid null references iam.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index crm_future_needs_target_status_idx
  on crm.future_needs(target_date, status);
create index crm_future_needs_party_status_idx
  on crm.future_needs(party_id, status);

create table crm.post_sale_policies (
  id uuid primary key default extensions.gen_random_uuid(),
  business_unit_id uuid not null references platform.business_units(id) on delete restrict,
  version_no integer not null,
  status text not null,
  steps_json jsonb not null,
  approved_by uuid null references iam.users(id) on delete restrict,
  published_at timestamptz null,
  constraint crm_post_sale_policies_bu_version_uq unique (business_unit_id, version_no)
);

create table crm.recovery_cases (
  id uuid primary key default extensions.gen_random_uuid(),
  party_id uuid not null references customer.parties(id) on delete restrict,
  original_opportunity_id uuid not null references crm.opportunities(id) on delete restrict,
  original_seller_id uuid null references commercial.seller_profiles(id) on delete restrict,
  recovery_owner_seller_id uuid null references commercial.seller_profiles(id) on delete restrict,
  source_closure_id uuid null references crm.opportunity_closures(id) on delete restrict,
  status text not null,
  opened_at timestamptz not null,
  closed_at timestamptz null,
  result_code text null,
  recovered_opportunity_id uuid null references crm.opportunities(id) on delete restrict,
  recovered_sales_order_id uuid null references sales.sales_orders(id) on delete restrict
);

create index crm_recovery_cases_status_owner_idx
  on crm.recovery_cases(status, recovery_owner_seller_id);
create index crm_recovery_cases_original_opportunity_idx
  on crm.recovery_cases(original_opportunity_id);

create table crm.recovery_attempts (
  id uuid primary key default extensions.gen_random_uuid(),
  recovery_case_id uuid not null references crm.recovery_cases(id) on delete restrict,
  actor_user_id uuid null references iam.users(id) on delete restrict,
  channel_code text not null,
  result_code text not null,
  solution_text text null,
  notes text null,
  attempted_at timestamptz not null
);

create index crm_recovery_attempts_case_attempted_idx
  on crm.recovery_attempts(recovery_case_id, attempted_at desc);

create or replace function crm.reject_recovery_attempt_mutation()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'CRM_RECOVERY_ATTEMPT_APPEND_ONLY';
end;
$$;

create trigger crm_recovery_attempts_append_only_trg
before update or delete on crm.recovery_attempts
for each row execute function crm.reject_recovery_attempt_mutation();

alter table crm.opportunity_closures enable row level security;
alter table crm.campaigns enable row level security;
alter table crm.attribution_touches enable row level security;
alter table crm.future_needs enable row level security;
alter table crm.post_sale_policies enable row level security;
alter table crm.recovery_cases enable row level security;
alter table crm.recovery_attempts enable row level security;

revoke all on crm.opportunity_closures, crm.campaigns, crm.attribution_touches,
  crm.future_needs, crm.post_sale_policies, crm.recovery_cases, crm.recovery_attempts
  from public, anon, authenticated;

grant select on crm.opportunity_closures, crm.campaigns, crm.attribution_touches,
  crm.future_needs, crm.post_sale_policies, crm.recovery_cases, crm.recovery_attempts
  to app_readonly;

grant select, insert, update on crm.campaigns, crm.future_needs, crm.post_sale_policies,
  crm.recovery_cases to app_api, app_worker;
grant select, insert, update on crm.attribution_touches to app_api, app_worker;
grant select, insert, update on crm.opportunity_closures to app_api, app_worker;
grant select, insert on crm.recovery_attempts to app_api, app_worker;
