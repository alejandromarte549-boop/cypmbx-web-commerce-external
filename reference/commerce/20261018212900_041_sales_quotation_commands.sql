-- CYPMBX FASE 4 — Sales Quotation commands, events, idempotency and immutability

create or replace function sales.emit_event(
  p_event_type text,p_aggregate_type text,p_aggregate_id uuid,p_business_unit_id uuid,p_idempotency_key text,p_payload jsonb
) returns uuid language plpgsql security definer set search_path=''
as $$
declare v_id uuid:=gen_random_uuid(); begin
  insert into events.outbox(id,event_type,schema_version,aggregate_domain,aggregate_type,aggregate_id,business_unit_id,actor_user_id,request_id,correlation_id,idempotency_key,payload)
  values(v_id,p_event_type,1,'SALES',p_aggregate_type,p_aggregate_id,p_business_unit_id,iam.current_actor_user_id(),iam.current_request_id(),iam.current_correlation_id(),p_idempotency_key,p_payload);
  return v_id;
end $$;
revoke all on function sales.emit_event(text,text,uuid,uuid,text,jsonb) from public,anon,authenticated;

create or replace function sales.guard_quotation_version_immutable()
returns trigger language plpgsql set search_path=''
as $$ begin
  if tg_op='DELETE' and old.status in ('ISSUED','SUPERSEDED') then raise exception 'QUOTE_VERSION_IMMUTABLE'; end if;
  if tg_op='UPDATE' and old.status='ISSUED' then
    if new.status='SUPERSEDED'
      and new.quotation_id=old.quotation_id and new.version_no=old.version_no and new.currency_code=old.currency_code
      and new.commercial_mode=old.commercial_mode and new.subtotal=old.subtotal and new.discount_amount=old.discount_amount
      and new.tax_amount=old.tax_amount and new.total=old.total and new.terms_snapshot=old.terms_snapshot
      and new.fiscal_request_snapshot is not distinct from old.fiscal_request_snapshot
      and new.layaway_terms_snapshot is not distinct from old.layaway_terms_snapshot
      and new.external_financing_snapshot is not distinct from old.external_financing_snapshot
      and new.logistics_quote_ref is not distinct from old.logistics_quote_ref
      and new.issued_at=old.issued_at and new.issued_by=old.issued_by
      and new.supersedes_version_id is not distinct from old.supersedes_version_id
      and new.created_at=old.created_at and new.created_by is not distinct from old.created_by
    then return new; end if;
    raise exception 'QUOTE_VERSION_IMMUTABLE';
  end if;
  if tg_op='UPDATE' and old.status='SUPERSEDED' then raise exception 'QUOTE_VERSION_IMMUTABLE'; end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end $$;
create trigger sales_quotation_versions_immutable before update or delete on sales.quotation_versions for each row execute function sales.guard_quotation_version_immutable();

create or replace function sales.guard_quotation_line_immutable()
returns trigger language plpgsql set search_path=''
as $$
declare v_status text; begin
  select status into v_status from sales.quotation_versions where id=old.quotation_version_id;
  if v_status in ('ISSUED','SUPERSEDED') then raise exception 'QUOTE_VERSION_IMMUTABLE'; end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end $$;
create trigger sales_quotation_lines_immutable before update or delete on sales.quotation_version_lines for each row execute function sales.guard_quotation_line_immutable();

create or replace function sales.guard_supersedes_same_quote()
returns trigger language plpgsql set search_path=''
as $$
declare v_quote uuid; begin
  if new.supersedes_version_id is null then return new; end if;
  select quotation_id into v_quote from sales.quotation_versions where id=new.supersedes_version_id;
  if v_quote is null or v_quote<>new.quotation_id then raise exception 'QUOTE_SUPERSEDES_INVALID'; end if;
  return new;
end $$;
create trigger sales_quotation_versions_supersedes_guard before insert or update of supersedes_version_id on sales.quotation_versions for each row execute function sales.guard_supersedes_same_quote();

create or replace function sales.create_quotation(
  p_business_unit_id uuid,p_party_id uuid,p_seller_profile_id uuid,p_quotation_number text,
  p_customer_profile_id uuid default null,p_opportunity_id uuid default null
) returns uuid language plpgsql security definer set search_path=''
as $$
declare v_actor uuid:=iam.current_actor_user_id(); v_id uuid:=gen_random_uuid(); p customer.parties%rowtype; s commercial.seller_profiles%rowtype; cp customer.customer_profiles%rowtype; begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not iam.has_permission('SALES.QUOTATIONS.CREATE',null,p_business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  select * into p from customer.parties where id=p_party_id;
  if p.id is null or p.status<>'ACTIVE' then raise exception 'QUOTE_PARTY_INVALID'; end if;
  select * into s from commercial.seller_profiles where id=p_seller_profile_id;
  if s.id is null or s.business_unit_id<>p_business_unit_id or s.status<>'ACTIVE' or s.ended_at is not null then raise exception 'QUOTE_SELLER_INVALID'; end if;
  if p_customer_profile_id is not null then
    select * into cp from customer.customer_profiles where id=p_customer_profile_id;
    if cp.id is null or cp.party_id<>p_party_id or cp.business_unit_id<>p_business_unit_id or cp.status<>'ACTIVE' then raise exception 'QUOTE_CUSTOMER_PROFILE_INVALID'; end if;
  end if;
  insert into sales.quotations(id,business_unit_id,party_id,customer_profile_id,opportunity_id,seller_profile_id,quotation_number,status,created_by,updated_by)
  values(v_id,p_business_unit_id,p_party_id,p_customer_profile_id,p_opportunity_id,p_seller_profile_id,p_quotation_number,'ACTIVE',v_actor,v_actor);
  perform audit.write_event('CREATE_SALES_QUOTATION','SALES','QUOTATION',v_id,null,jsonb_build_object('quotation_number',p_quotation_number,'party_id',p_party_id,'seller_profile_id',p_seller_profile_id),null,'INFO');
  perform sales.emit_event('sales.quotation.created.v1','QUOTATION',v_id,p_business_unit_id,'sales:quotation:create:'||v_id::text,jsonb_build_object('quotation_id',v_id,'quotation_number',p_quotation_number,'party_id',p_party_id,'seller_profile_id',p_seller_profile_id));
  return v_id;
end $$;

create or replace function sales.create_quotation_version(
  p_quotation_id uuid,p_currency_code text,p_commercial_mode text,p_lines jsonb,
  p_terms_snapshot jsonb default '{}'::jsonb,p_fiscal_request_snapshot jsonb default null,
  p_layaway_terms_snapshot jsonb default null,p_external_financing_snapshot jsonb default null,
  p_logistics_quote_ref text default null,p_idempotency_key text default null
) returns uuid language plpgsql security definer set search_path=''
as $$
declare q sales.quotations%rowtype; v_actor uuid:=iam.current_actor_user_id(); v_id uuid:=gen_random_uuid(); v_version integer; v_supersedes uuid; l jsonb; v_hash text; idem events.idempotency_keys%rowtype; begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into q from sales.quotations where id=p_quotation_id for update;
  if q.id is null then raise exception 'NOT_FOUND'; end if;
  if q.status<>'ACTIVE' then raise exception 'QUOTE_INVALID_STATE'; end if;
  if not iam.has_permission('SALES.QUOTATIONS.EDIT',null,q.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if jsonb_typeof(p_lines)<>'array' or jsonb_array_length(p_lines)=0 then raise exception 'QUOTE_LINES_REQUIRED'; end if;
  if exists(select 1 from sales.quotation_versions where quotation_id=q.id and status='DRAFT') then raise exception 'QUOTE_DRAFT_VERSION_EXISTS'; end if;

  if p_idempotency_key is not null then
    v_hash:=encode(extensions.digest(convert_to(jsonb_build_object('quotation_id',p_quotation_id,'currency',p_currency_code,'mode',p_commercial_mode,'lines',p_lines,'terms',p_terms_snapshot)::text,'UTF8'),'sha256'),'hex');
    select * into idem from events.idempotency_keys where scope='sales:create_quotation_version:'||q.business_unit_id::text and idempotency_key=p_idempotency_key for update;
    if idem.id is not null then
      if btrim(idem.request_hash)<>v_hash then raise exception 'IDEMPOTENCY_CONFLICT'; end if;
      if idem.state='COMPLETED' and idem.response_ref is not null then return idem.response_ref::uuid; end if;
      raise exception 'IDEMPOTENCY_IN_PROGRESS';
    end if;
    insert into events.idempotency_keys(scope,idempotency_key,request_hash,state,actor_user_id,request_id)
    values('sales:create_quotation_version:'||q.business_unit_id::text,p_idempotency_key,v_hash,'IN_PROGRESS',v_actor,iam.current_request_id());
  end if;

  select coalesce(max(version_no),0)+1 into v_version from sales.quotation_versions where quotation_id=q.id;
  v_supersedes:=q.current_version_id;
  insert into sales.quotation_versions(id,quotation_id,version_no,status,currency_code,commercial_mode,terms_snapshot,fiscal_request_snapshot,layaway_terms_snapshot,external_financing_snapshot,logistics_quote_ref,supersedes_version_id,created_by)
  values(v_id,q.id,v_version,'DRAFT',p_currency_code,p_commercial_mode,coalesce(p_terms_snapshot,'{}'::jsonb),p_fiscal_request_snapshot,p_layaway_terms_snapshot,p_external_financing_snapshot,p_logistics_quote_ref,v_supersedes,v_actor);

  for l in select value from jsonb_array_elements(p_lines)
  loop
    insert into sales.quotation_version_lines(
      quotation_version_id,line_no,line_type,product_id,description_snapshot,quantity,warehouse_id,cost_version_id,cost_snapshot,
      bp_assignment_id,bp_profile_version_id,price_level_id,bp_authorization_id,mathematical_price_snapshot,unit_price,
      discount_amount,tax_rate_snapshot,tax_amount,subtotal,total,service_code,metadata,created_by
    ) values(
      v_id,(l->>'line_no')::integer,upper(l->>'line_type'),nullif(l->>'product_id','')::uuid,l->>'description_snapshot',(l->>'quantity')::numeric,
      nullif(l->>'warehouse_id','')::uuid,nullif(l->>'cost_version_id','')::uuid,coalesce((l->>'cost_snapshot')::numeric,0),
      nullif(l->>'bp_assignment_id','')::uuid,nullif(l->>'bp_profile_version_id','')::uuid,nullif(l->>'price_level_id','')::uuid,nullif(l->>'bp_authorization_id','')::uuid,
      nullif(l->>'mathematical_price_snapshot','')::numeric,(l->>'unit_price')::numeric,coalesce((l->>'discount_amount')::numeric,0),
      coalesce((l->>'tax_rate_snapshot')::numeric,0),coalesce((l->>'tax_amount')::numeric,0),coalesce((l->>'subtotal')::numeric,0),coalesce((l->>'total')::numeric,0),
      nullif(l->>'service_code',''),coalesce(l->'metadata','{}'::jsonb),v_actor
    );
  end loop;

  perform audit.write_event('CREATE_SALES_QUOTATION_VERSION','SALES','QUOTATION_VERSION',v_id,null,jsonb_build_object('quotation_id',q.id,'version_no',v_version,'commercial_mode',p_commercial_mode),null,'INFO');
  if p_idempotency_key is not null then
    update events.idempotency_keys set state='COMPLETED',response_status=201,response_ref=v_id::text,response_body=jsonb_build_object('quotation_version_id',v_id),completed_at=now()
     where scope='sales:create_quotation_version:'||q.business_unit_id::text and idempotency_key=p_idempotency_key;
  end if;
  return v_id;
exception when others then
  if p_idempotency_key is not null then
    update events.idempotency_keys set state='FAILED',last_error=sqlerrm where scope='sales:create_quotation_version:'||coalesce(q.business_unit_id,'00000000-0000-0000-0000-000000000000'::uuid)::text and idempotency_key=p_idempotency_key and state='IN_PROGRESS';
  end if;
  raise;
end $$;

create or replace function sales.issue_quotation_version(p_quotation_version_id uuid,p_idempotency_key text)
returns uuid language plpgsql security definer set search_path=''
as $$
declare v sales.quotation_versions%rowtype; q sales.quotations%rowtype; s commercial.seller_profiles%rowtype; p customer.parties%rowtype; cp customer.customer_profiles%rowtype; r record; v_actor uuid:=iam.current_actor_user_id(); v_sub numeric:=0; v_disc numeric:=0; v_tax numeric:=0; v_total numeric:=0; v_hash text; idem events.idempotency_keys%rowtype; begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_idempotency_key is null or btrim(p_idempotency_key)='' then raise exception 'IDEMPOTENCY_KEY_REQUIRED'; end if;
  select * into v from sales.quotation_versions where id=p_quotation_version_id for update;
  if v.id is null then raise exception 'NOT_FOUND'; end if;
  select * into q from sales.quotations where id=v.quotation_id for update;
  if q.status<>'ACTIVE' then raise exception 'QUOTE_INVALID_STATE'; end if;
  if v.status='ISSUED' then return v.id; end if;
  if v.status<>'DRAFT' then raise exception 'QUOTE_VERSION_NOT_DRAFT'; end if;
  if not iam.has_permission('SALES.QUOTATIONS.ISSUE',null,q.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;

  v_hash:=encode(extensions.digest(convert_to(jsonb_build_object('quotation_version_id',v.id)::text,'UTF8'),'sha256'),'hex');
  select * into idem from events.idempotency_keys where scope='sales:issue_quotation_version:'||q.business_unit_id::text and idempotency_key=p_idempotency_key for update;
  if idem.id is not null then
    if btrim(idem.request_hash)<>v_hash then raise exception 'IDEMPOTENCY_CONFLICT'; end if;
    if idem.state='COMPLETED' and idem.response_ref is not null then return idem.response_ref::uuid; end if;
    raise exception 'IDEMPOTENCY_IN_PROGRESS';
  end if;
  insert into events.idempotency_keys(scope,idempotency_key,request_hash,state,actor_user_id,request_id)
  values('sales:issue_quotation_version:'||q.business_unit_id::text,p_idempotency_key,v_hash,'IN_PROGRESS',v_actor,iam.current_request_id());

  select * into p from customer.parties where id=q.party_id;
  if p.id is null or p.status<>'ACTIVE' then raise exception 'QUOTE_PARTY_INVALID'; end if;
  select * into s from commercial.seller_profiles where id=q.seller_profile_id;
  if s.id is null or s.business_unit_id<>q.business_unit_id or s.status<>'ACTIVE' or s.ended_at is not null then raise exception 'QUOTE_SELLER_INVALID'; end if;
  if q.customer_profile_id is not null then
    select * into cp from customer.customer_profiles where id=q.customer_profile_id;
    if cp.id is null or cp.party_id<>q.party_id or cp.business_unit_id<>q.business_unit_id or cp.status<>'ACTIVE' then raise exception 'QUOTE_CUSTOMER_PROFILE_INVALID'; end if;
  end if;
  if not exists(select 1 from sales.quotation_version_lines where quotation_version_id=v.id) then raise exception 'QUOTE_LINES_REQUIRED'; end if;

  for r in
    select l.*,prod.status product_status,prod.business_unit_id product_bu,prod.product_type,
           w.status warehouse_status,w.business_unit_id warehouse_bu,w.allows_sales,
           pa.status assignment_status,pa.valid_from assignment_from,pa.valid_to assignment_to,pa.product_id assignment_product,pa.profile_version_id assignment_profile_version,
           pv.status profile_version_status,pl.final_price bp_final_price,pl.raw_price bp_raw_price,pl.price_level bp_level,
           ba.status auth_status,ba.expires_at auth_expires,ba.product_assignment_id auth_assignment,ba.price_level_id auth_price_level,ba.seller_profile_id auth_seller,ba.operation_type auth_operation_type,ba.operation_ref auth_operation_ref
    from sales.quotation_version_lines l
    left join inventory.products prod on prod.id=l.product_id
    left join inventory.warehouses w on w.id=l.warehouse_id
    left join bp.product_assignments pa on pa.id=l.bp_assignment_id
    left join bp.profile_versions pv on pv.id=l.bp_profile_version_id
    left join bp.price_levels pl on pl.id=l.price_level_id
    left join bp.price_authorizations ba on ba.id=l.bp_authorization_id
    where l.quotation_version_id=v.id order by l.line_no
  loop
    if r.line_type='PRODUCT' then
      if r.product_id is null or r.product_status<>'ACTIVE' or r.product_bu<>q.business_unit_id then raise exception 'QUOTE_PRODUCT_INVALID'; end if;
      if r.warehouse_id is not null and (r.warehouse_status<>'ACTIVE' or r.warehouse_bu<>q.business_unit_id or not r.allows_sales) then raise exception 'QUOTE_WAREHOUSE_INVALID'; end if;
    end if;
    if r.product_id is not null then
      if r.bp_assignment_id is null or r.bp_profile_version_id is null or r.price_level_id is null then raise exception 'BP_AUTHORIZATION_REQUIRED'; end if;
      if r.assignment_product<>r.product_id or r.assignment_status not in ('TESTING','EVALUATING','VALIDATED') or r.assignment_from>now() or (r.assignment_to is not null and r.assignment_to<=now()) then raise exception 'BP_PRICE_OUTSIDE_POLICY'; end if;
      if r.assignment_profile_version<>r.bp_profile_version_id or r.profile_version_status<>'PUBLISHED' then raise exception 'BP_PRICE_OUTSIDE_POLICY'; end if;
      if r.bp_final_price is null or r.unit_price<>r.bp_final_price then raise exception 'BP_PRICE_OUTSIDE_POLICY'; end if;
      if r.bp_level>=6 then
        if r.bp_authorization_id is null or r.auth_status<>'APPROVED' or (r.auth_expires is not null and r.auth_expires<=now())
           or r.auth_assignment<>r.bp_assignment_id or r.auth_price_level<>r.price_level_id
           or (r.auth_seller is not null and r.auth_seller<>q.seller_profile_id)
           or r.auth_operation_type<>'QUOTATION' or r.auth_operation_ref<>v.id::text then raise exception 'BP_AUTHORIZATION_REQUIRED'; end if;
      end if;
    end if;
    if r.discount_amount>round(r.quantity*r.unit_price,4) then raise exception 'QUOTE_TOTAL_MISMATCH'; end if;
    update sales.quotation_version_lines
       set subtotal=round(r.quantity*r.unit_price-r.discount_amount,4),
           tax_amount=round((r.quantity*r.unit_price-r.discount_amount)*r.tax_rate_snapshot,4),
           total=round((r.quantity*r.unit_price-r.discount_amount)*(1+r.tax_rate_snapshot),4)
     where id=r.id;
    if r.bp_level>=6 then
      perform bp.consume_price_authorization(r.bp_authorization_id,'QUOTATION',v.id::text,'sales:quote:auth:'||v.id::text||':'||r.line_no::text);
    end if;
  end loop;

  select coalesce(sum(subtotal),0),coalesce(sum(discount_amount),0),coalesce(sum(tax_amount),0),coalesce(sum(total),0)
    into v_sub,v_disc,v_tax,v_total from sales.quotation_version_lines where quotation_version_id=v.id;

  if q.current_version_id is not null then
    update sales.quotation_versions set status='SUPERSEDED' where id=q.current_version_id and status='ISSUED';
    perform sales.emit_event('sales.quotation_version.superseded.v1','QUOTATION_VERSION',q.current_version_id,q.business_unit_id,'sales:quotation_version:supersede:'||q.current_version_id::text,jsonb_build_object('quotation_id',q.id,'superseded_version_id',q.current_version_id,'replacement_version_id',v.id));
  end if;
  update sales.quotation_versions set status='ISSUED',subtotal=v_sub,discount_amount=v_disc,tax_amount=v_tax,total=v_total,issued_at=now(),issued_by=v_actor where id=v.id;
  update sales.quotations set current_version_id=v.id,customer_profile_id=coalesce(customer_profile_id,(select id from customer.customer_profiles where party_id=q.party_id and business_unit_id=q.business_unit_id and status='ACTIVE' order by created_at limit 1)),updated_at=now(),updated_by=v_actor,version_no=version_no+1 where id=q.id;
  perform audit.write_event('ISSUE_SALES_QUOTATION_VERSION','SALES','QUOTATION_VERSION',v.id,jsonb_build_object('status','DRAFT'),jsonb_build_object('status','ISSUED','subtotal',v_sub,'discount_amount',v_disc,'tax_amount',v_tax,'total',v_total),null,'INFO');
  perform sales.emit_event('sales.quotation_version.issued.v1','QUOTATION_VERSION',v.id,q.business_unit_id,p_idempotency_key,jsonb_build_object('quotation_id',q.id,'quotation_version_id',v.id,'version_no',v.version_no,'currency_code',v.currency_code,'commercial_mode',v.commercial_mode,'total',v_total));
  update events.idempotency_keys set state='COMPLETED',response_status=200,response_ref=v.id::text,response_body=jsonb_build_object('quotation_version_id',v.id),completed_at=now()
   where scope='sales:issue_quotation_version:'||q.business_unit_id::text and idempotency_key=p_idempotency_key;
  return v.id;
exception when others then
  if p_idempotency_key is not null and q.business_unit_id is not null then
    update events.idempotency_keys set state='FAILED',last_error=sqlerrm where scope='sales:issue_quotation_version:'||q.business_unit_id::text and idempotency_key=p_idempotency_key and state='IN_PROGRESS';
  end if;
  raise;
end $$;

create or replace function sales.cancel_quotation(p_quotation_id uuid,p_reason text)
returns uuid language plpgsql security definer set search_path=''
as $$
declare q sales.quotations%rowtype; v_actor uuid:=iam.current_actor_user_id(); begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into q from sales.quotations where id=p_quotation_id for update;
  if q.id is null then raise exception 'NOT_FOUND'; end if;
  if q.status='CANCELLED' then return q.id; end if;
  if q.status<>'ACTIVE' then raise exception 'QUOTE_INVALID_STATE'; end if;
  if not iam.has_permission('SALES.QUOTATIONS.CANCEL',null,q.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if p_reason is null or btrim(p_reason)='' then raise exception 'QUOTE_CANCEL_REASON_REQUIRED'; end if;
  update sales.quotation_versions set status='CANCELLED' where quotation_id=q.id and status='DRAFT';
  update sales.quotations set status='CANCELLED',cancelled_at=now(),cancelled_by=v_actor,cancel_reason=p_reason,updated_at=now(),updated_by=v_actor,version_no=version_no+1 where id=q.id;
  perform audit.write_event('CANCEL_SALES_QUOTATION','SALES','QUOTATION',q.id,jsonb_build_object('status',q.status),jsonb_build_object('status','CANCELLED'),p_reason,'WARN');
  perform sales.emit_event('sales.quotation.cancelled.v1','QUOTATION',q.id,q.business_unit_id,'sales:quotation:cancel:'||q.id::text,jsonb_build_object('quotation_id',q.id,'reason',p_reason));
  return q.id;
end $$;

create or replace function sales.requote(p_quotation_id uuid)
returns uuid language plpgsql security definer set search_path=''
as $$
declare q sales.quotations%rowtype; oldv sales.quotation_versions%rowtype; v_actor uuid:=iam.current_actor_user_id(); v_id uuid:=gen_random_uuid(); v_version integer; begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into q from sales.quotations where id=p_quotation_id for update;
  if q.id is null or q.status<>'ACTIVE' or q.current_version_id is null then raise exception 'QUOTE_REQUOTE_REQUIRED'; end if;
  if not iam.has_permission('SALES.QUOTATIONS.EDIT',null,q.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if exists(select 1 from sales.quotation_versions where quotation_id=q.id and status='DRAFT') then raise exception 'QUOTE_DRAFT_VERSION_EXISTS'; end if;
  select * into oldv from sales.quotation_versions where id=q.current_version_id;
  if oldv.status<>'ISSUED' then raise exception 'QUOTE_VERSION_NOT_ISSUED'; end if;
  select coalesce(max(version_no),0)+1 into v_version from sales.quotation_versions where quotation_id=q.id;
  insert into sales.quotation_versions(id,quotation_id,version_no,status,currency_code,commercial_mode,terms_snapshot,fiscal_request_snapshot,layaway_terms_snapshot,external_financing_snapshot,logistics_quote_ref,supersedes_version_id,created_by)
  values(v_id,q.id,v_version,'DRAFT',oldv.currency_code,oldv.commercial_mode,oldv.terms_snapshot,oldv.fiscal_request_snapshot,oldv.layaway_terms_snapshot,oldv.external_financing_snapshot,oldv.logistics_quote_ref,oldv.id,v_actor);
  insert into sales.quotation_version_lines(quotation_version_id,line_no,line_type,product_id,description_snapshot,quantity,warehouse_id,cost_version_id,cost_snapshot,bp_assignment_id,bp_profile_version_id,price_level_id,bp_authorization_id,mathematical_price_snapshot,unit_price,discount_amount,tax_rate_snapshot,tax_amount,subtotal,total,service_code,metadata,created_by)
  select v_id,line_no,line_type,product_id,description_snapshot,quantity,warehouse_id,cost_version_id,cost_snapshot,bp_assignment_id,bp_profile_version_id,price_level_id,null,mathematical_price_snapshot,unit_price,discount_amount,tax_rate_snapshot,tax_amount,subtotal,total,service_code,metadata,v_actor
  from sales.quotation_version_lines where quotation_version_id=oldv.id order by line_no;
  perform audit.write_event('REQUOTE_SALES_QUOTATION','SALES','QUOTATION_VERSION',v_id,null,jsonb_build_object('quotation_id',q.id,'version_no',v_version,'supersedes_version_id',oldv.id),null,'INFO');
  return v_id;
end $$;

revoke all on function sales.create_quotation(uuid,uuid,uuid,text,uuid,uuid) from public,anon,authenticated;
revoke all on function sales.create_quotation_version(uuid,text,text,jsonb,jsonb,jsonb,jsonb,jsonb,text,text) from public,anon,authenticated;
revoke all on function sales.issue_quotation_version(uuid,text) from public,anon,authenticated;
revoke all on function sales.cancel_quotation(uuid,text) from public,anon,authenticated;
revoke all on function sales.requote(uuid) from public,anon,authenticated;
grant execute on function sales.create_quotation(uuid,uuid,uuid,text,uuid,uuid) to app_api;
grant execute on function sales.create_quotation_version(uuid,text,text,jsonb,jsonb,jsonb,jsonb,jsonb,text,text) to app_api;
grant execute on function sales.issue_quotation_version(uuid,text) to app_api;
grant execute on function sales.cancel_quotation(uuid,text) to app_api;
grant execute on function sales.requote(uuid) to app_api;
