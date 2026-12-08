-- CYPMBX FASE 9 / ST-9-11 — Sales Source-Reference Integration
-- Canonical sources: 14A_DICCIONARIO_FISICO_CRM_COMMUNICATIONS_BOT, 14B_CONTRATOS_CRM_WHATSAPP_CHATBOT.
-- Scope: formalize CRM opportunity references in Sales only. API commands/views are ST-9-12; permissions/seeds ST-9-13; final RLS/grants ST-9-14; workers/full acceptance ST-9-15.

-- sales.quotations already owns an optional source-reference column named opportunity_id.
-- ST-9-11 formalizes it as the canonical CRM opportunity FK rather than duplicating it.
alter table sales.quotations
  add constraint sales_quotations_crm_opportunity_fk
  foreign key (opportunity_id)
  references crm.opportunities(id)
  on delete restrict;

-- Sales orders preserve CRM origin independently of quotation lifecycle when the order originated from CRM.
alter table sales.sales_orders
  add column crm_opportunity_id uuid null;

alter table sales.sales_orders
  add constraint sales_orders_crm_opportunity_fk
  foreign key (crm_opportunity_id)
  references crm.opportunities(id)
  on delete restrict;

create index sales_orders_crm_opportunity_idx
  on sales.sales_orders(crm_opportunity_id)
  where crm_opportunity_id is not null;

-- Cross-domain reference validation: Sales keeps ownership of quotation/order while CRM keeps ownership
-- of opportunity. Party and business-unit identity cannot silently diverge across that reference.
create or replace function sales.assert_crm_opportunity_scope(
  p_opportunity_id uuid,
  p_party_id uuid,
  p_business_unit_id uuid
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_party_id uuid;
  v_business_unit_id uuid;
begin
  if p_opportunity_id is null then
    return;
  end if;

  select o.party_id, o.business_unit_id
    into v_party_id, v_business_unit_id
  from crm.opportunities o
  where o.id = p_opportunity_id;

  if not found then
    raise exception 'SALES_CRM_OPPORTUNITY_NOT_FOUND';
  end if;

  if v_party_id is distinct from p_party_id
     or v_business_unit_id is distinct from p_business_unit_id then
    raise exception 'SALES_CRM_OPPORTUNITY_SCOPE_MISMATCH';
  end if;
end;
$$;

revoke all on function sales.assert_crm_opportunity_scope(uuid,uuid,uuid) from public, anon, authenticated;
grant execute on function sales.assert_crm_opportunity_scope(uuid,uuid,uuid) to app_api, app_worker;

create or replace function sales.quotation_crm_source_reference_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform sales.assert_crm_opportunity_scope(new.opportunity_id,new.party_id,new.business_unit_id);
  return new;
end;
$$;

create trigger sales_quotations_crm_source_reference_guard_trg
before insert or update of opportunity_id,party_id,business_unit_id
on sales.quotations
for each row execute function sales.quotation_crm_source_reference_guard();

create or replace function sales.sales_order_crm_source_reference_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_quotation_opportunity_id uuid;
begin
  perform sales.assert_crm_opportunity_scope(new.crm_opportunity_id,new.party_id,new.business_unit_id);

  if new.accepted_quotation_version_id is not null then
    select q.opportunity_id
      into v_quotation_opportunity_id
    from sales.quotation_versions qv
    join sales.quotations q on q.id = qv.quotation_id
    where qv.id = new.accepted_quotation_version_id;

    if not found then
      raise exception 'SALES_ACCEPTED_QUOTATION_VERSION_NOT_FOUND';
    end if;

    if v_quotation_opportunity_id is not null
       and new.crm_opportunity_id is distinct from v_quotation_opportunity_id then
      raise exception 'SALES_CRM_ORIGIN_NOT_PRESERVED';
    end if;
  end if;

  return new;
end;
$$;

create trigger sales_orders_crm_source_reference_guard_trg
before insert or update of crm_opportunity_id,accepted_quotation_version_id,party_id,business_unit_id
on sales.sales_orders
for each row execute function sales.sales_order_crm_source_reference_guard();

comment on column sales.quotations.opportunity_id is
  'Canonical optional source reference to crm.opportunities. Sales retains quotation ownership; CRM retains opportunity ownership.';
comment on column sales.sales_orders.crm_opportunity_id is
  'Canonical optional CRM origin reference for funnel continuity. Required by service command when order originates from a CRM-linked quotation/opportunity.';
