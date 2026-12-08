-- ST-9-15 corrective hardening: crm.opportunity_interests has no active flag.
-- A SELECTED interest is the canonical product-selection evidence.
create or replace function crm.assert_opportunity_stage_requirements(
  p_opportunity_id uuid,
  p_stage_id uuid,
  p_reason_code text default null,
  p_reason_text text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_opp crm.opportunities%rowtype;
  v_stage crm.pipeline_stages%rowtype;
  v_reason crm.loss_reasons%rowtype;
begin
  select * into v_opp from crm.opportunities where id=p_opportunity_id;
  if not found then raise exception 'NOT_FOUND'; end if;
  select * into v_stage from crm.pipeline_stages where id=p_stage_id and pipeline_version_id=v_opp.pipeline_version_id;
  if not found then raise exception 'CRM_STAGE_SCOPE_INVALID'; end if;

  if v_stage.requires_product
     and v_opp.primary_product_id is null
     and not exists(
       select 1 from crm.opportunity_interests oi
       where oi.opportunity_id=v_opp.id and oi.interest_type='SELECTED'
     ) then
    raise exception 'CRM_STAGE_PRODUCT_REQUIRED';
  end if;

  if v_stage.requires_next_action
     and not exists(
       select 1 from crm.opportunity_sla_state s
       where s.opportunity_id=v_opp.id and s.next_action_task_id is not null and s.next_action_due_at is not null
     ) then
    raise exception 'CRM_NEXT_ACTION_REQUIRED';
  end if;

  if v_stage.requires_loss_reason then
    if nullif(btrim(p_reason_code),'') is null then raise exception 'CRM_STAGE_LOSS_REASON_REQUIRED'; end if;
    select * into v_reason
    from crm.loss_reasons lr
    where lr.business_unit_id=v_opp.business_unit_id and lr.code=p_reason_code and lr.active
    limit 1;
    if not found then raise exception 'CRM_STAGE_LOSS_REASON_INVALID'; end if;
    if v_reason.requires_explanation and nullif(btrim(p_reason_text),'') is null then
      raise exception 'CRM_LOSS_REASON_EXPLANATION_REQUIRED';
    end if;
  end if;

  if v_stage.requires_sales_link
     and not exists(select 1 from sales.quotations q where q.opportunity_id=v_opp.id)
     and not exists(select 1 from sales.sales_orders so where so.crm_opportunity_id=v_opp.id) then
    raise exception 'CRM_STAGE_SALES_LINK_REQUIRED';
  end if;
end;
$$;

revoke all on function crm.assert_opportunity_stage_requirements(uuid,uuid,text,text)
  from public,anon,authenticated,app_api,app_worker;
