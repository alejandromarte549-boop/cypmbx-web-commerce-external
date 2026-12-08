-- CYPMBX FASE 4 — Sales Order commands, lifecycle, reservation orchestration and idempotency

create or replace function sales.guard_sales_order_transition()
returns trigger language plpgsql set search_path=''
as $$ begin
  if new.status=old.status then return new; end if;
  if old.status in ('EXPIRED','CANCELLED','COMPLETED') then raise exception 'SALES_ORDER_INVALID_STATE'; end if;
  if old.status='DRAFT' and new.status not in ('RESERVED','EXPIRED','CANCELLED') then raise exception 'SALES_ORDER_INVALID_STATE'; end if;
  if old.status='RESERVED' and new.status not in ('CONFIRMED','EXPIRED','CANCELLED') then raise exception 'SALES_ORDER_INVALID_STATE'; end if;
  if old.status='CONFIRMED' and new.status not in ('FULFILLING','CANCELLED') then raise exception 'SALES_ORDER_INVALID_STATE'; end if;
  if old.status='FULFILLING' and new.status<>'COMPLETED' then raise exception 'SALES_ORDER_INVALID_STATE'; end if;
  return new;
end $$;
create trigger sales_orders_transition_guard before update of status on sales.sales_orders for each row execute function sales.guard_sales_order_transition();

create or replace function sales.guard_sales_order_line_snapshot()
returns trigger language plpgsql set search_path=''
as $$ begin
  if tg_op='DELETE' then raise exception 'SALES_ORDER_LINE_IMMUTABLE'; end if;
  if new.sales_order_id<>old.sales_order_id or new.line_no<>old.line_no
     or new.source_quotation_version_line_id is distinct from old.source_quotation_version_line_id
     or new.line_type<>old.line_type or new.product_id is distinct from old.product_id
     or new.description_snapshot<>old.description_snapshot or new.quantity<>old.quantity
     or new.warehouse_id is distinct from old.warehouse_id or new.cost_snapshot<>old.cost_snapshot
     or new.bp_assignment_id is distinct from old.bp_assignment_id
     or new.bp_profile_version_id is distinct from old.bp_profile_version_id
     or new.price_level_id is distinct from old.price_level_id
     or new.bp_authorization_id is distinct from old.bp_authorization_id
     or new.mathematical_price_snapshot is distinct from old.mathematical_price_snapshot
     or new.unit_price<>old.unit_price or new.discount_amount<>old.discount_amount
     or new.tax_rate_snapshot<>old.tax_rate_snapshot or new.tax_amount<>old.tax_amount
     or new.subtotal<>old.subtotal or new.total<>old.total
     or new.created_at<>old.created_at or new.created_by is distinct from old.created_by
  then raise exception 'SALES_ORDER_LINE_IMMUTABLE'; end if;
  return new;
end $$;
create trigger sales_order_lines_snapshot_guard before update or delete on sales.sales_order_lines for each row execute function sales.guard_sales_order_line_snapshot();

create or replace function sales.create_order_from_quotation_version(
  p_quotation_version_id uuid,
  p_legal_entity_id uuid,
  p_order_number text,
  p_reservation_expires_at timestamptz,
  p_reservation_lines jsonb,
  p_idempotency_key text
) returns uuid language plpgsql security definer set search_path=''
as $$
declare
  v_actor uuid:=iam.current_actor_user_id(); v_id uuid:=gen_random_uuid(); v_reservation uuid; v_hash text;
  v sales.quotation_versions%rowtype; q sales.quotations%rowtype; bu platform.business_units%rowtype;
  idem events.idempotency_keys%rowtype; r record; alloc jsonb; v_inventory_lines jsonb:='[]'::jsonb; v_stock_count int:=0; v_alloc_sum numeric;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_idempotency_key is null or btrim(p_idempotency_key)='' then raise exception 'IDEMPOTENCY_KEY_REQUIRED'; end if;
  if p_order_number is null or btrim(p_order_number)='' then raise exception 'VALIDATION_ERROR: order_number'; end if;

  select * into v from sales.quotation_versions where id=p_quotation_version_id for update;
  if v.id is null then raise exception 'NOT_FOUND'; end if;
  select * into q from sales.quotations where id=v.quotation_id for update;
  if q.id is null then raise exception 'NOT_FOUND'; end if;
  if not iam.has_permission('SALES.ORDERS.CREATE',p_legal_entity_id,q.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;

  v_hash:=encode(extensions.digest(convert_to(jsonb_build_object(
    'quotation_version_id',v.id,'legal_entity_id',p_legal_entity_id,'order_number',p_order_number,
    'reservation_expires_at',p_reservation_expires_at,'reservation_lines',coalesce(p_reservation_lines,'[]'::jsonb)
  )::text,'UTF8'),'sha256'),'hex');
  select * into idem from events.idempotency_keys where scope='sales:create_order:'||q.business_unit_id::text and idempotency_key=p_idempotency_key for update;
  if idem.id is not null then
    if btrim(idem.request_hash)<>v_hash then raise exception 'IDEMPOTENCY_CONFLICT'; end if;
    if idem.state='COMPLETED' and idem.response_ref is not null then return idem.response_ref::uuid; end if;
    raise exception 'IDEMPOTENCY_IN_PROGRESS';
  end if;
  insert into events.idempotency_keys(scope,idempotency_key,request_hash,state,actor_user_id,request_id)
  values('sales:create_order:'||q.business_unit_id::text,p_idempotency_key,v_hash,'IN_PROGRESS',v_actor,iam.current_request_id());

  if q.status<>'ACTIVE' or v.status<>'ISSUED' or q.current_version_id<>v.id then raise exception 'QUOTE_VERSION_NOT_ISSUED'; end if;
  if not exists(select 1 from customer.parties p where p.id=q.party_id and p.status='ACTIVE') then raise exception 'QUOTE_REQUOTE_REQUIRED'; end if;
  if q.customer_profile_id is not null and not exists(
    select 1 from customer.customer_profiles cp where cp.id=q.customer_profile_id and cp.party_id=q.party_id and cp.business_unit_id=q.business_unit_id and cp.status='ACTIVE'
  ) then raise exception 'QUOTE_REQUOTE_REQUIRED'; end if;
  if not exists(select 1 from commercial.seller_profiles s where s.id=q.seller_profile_id and s.business_unit_id=q.business_unit_id and s.status='ACTIVE' and s.ended_at is null) then raise exception 'QUOTE_REQUOTE_REQUIRED'; end if;
  select * into bu from platform.business_units where id=q.business_unit_id;
  if bu.id is null or bu.status<>'ACTIVE' then raise exception 'QUOTE_REQUOTE_REQUIRED'; end if;
  if bu.legal_entity_id is not null and bu.legal_entity_id<>p_legal_entity_id then raise exception 'SALES_ORDER_LEGAL_ENTITY_INVALID'; end if;
  if not exists(select 1 from platform.legal_entities le where le.id=p_legal_entity_id and le.status='ACTIVE') then raise exception 'SALES_ORDER_LEGAL_ENTITY_INVALID'; end if;
  if not exists(select 1 from platform.currencies c where c.code=v.currency_code and c.active) then raise exception 'QUOTE_REQUOTE_REQUIRED'; end if;

  for r in
    select l.*,p.status product_status,p.business_unit_id product_bu,p.product_type,
           w.status warehouse_status,w.business_unit_id warehouse_bu,w.allows_sales,
           pa.status assignment_status,pa.valid_from assignment_from,pa.valid_to assignment_to,pa.product_id assignment_product,pa.profile_version_id assignment_profile_version,
           pv.status profile_version_status,pl.final_price current_bp_price,pl.price_level bp_level,
           ba.status auth_status,ba.product_assignment_id auth_assignment,ba.price_level_id auth_price_level,ba.seller_profile_id auth_seller,ba.operation_type auth_operation_type,ba.operation_ref auth_operation_ref
    from sales.quotation_version_lines l
    left join inventory.products p on p.id=l.product_id
    left join inventory.warehouses w on w.id=l.warehouse_id
    left join bp.product_assignments pa on pa.id=l.bp_assignment_id
    left join bp.profile_versions pv on pv.id=l.bp_profile_version_id
    left join bp.price_levels pl on pl.id=l.price_level_id
    left join bp.price_authorizations ba on ba.id=l.bp_authorization_id
    where l.quotation_version_id=v.id order by l.line_no
  loop
    if r.product_id is not null then
      if r.product_status<>'ACTIVE' or r.product_bu<>q.business_unit_id then raise exception 'QUOTE_REQUOTE_REQUIRED'; end if;
      if r.bp_assignment_id is null or r.bp_profile_version_id is null or r.price_level_id is null then raise exception 'QUOTE_REQUOTE_REQUIRED'; end if;
      if r.assignment_product<>r.product_id or r.assignment_status not in ('TESTING','EVALUATING','VALIDATED')
         or r.assignment_from>now() or (r.assignment_to is not null and r.assignment_to<=now())
         or r.assignment_profile_version<>r.bp_profile_version_id or r.profile_version_status<>'PUBLISHED'
         or r.current_bp_price is null or r.current_bp_price<>r.unit_price
      then raise exception 'QUOTE_REQUOTE_REQUIRED'; end if;
      if r.bp_level>=6 then
        if r.bp_authorization_id is null or r.auth_status<>'USED'
           or r.auth_assignment<>r.bp_assignment_id or r.auth_price_level<>r.price_level_id
           or (r.auth_seller is not null and r.auth_seller<>q.seller_profile_id)
           or r.auth_operation_type<>'QUOTATION' or r.auth_operation_ref<>v.id::text
        then raise exception 'QUOTE_REQUOTE_REQUIRED'; end if;
      end if;
      if r.product_type='STOCK' then
        v_stock_count:=v_stock_count+1;
        if r.warehouse_id is null or r.warehouse_status<>'ACTIVE' or r.warehouse_bu<>q.business_unit_id or not r.allows_sales then raise exception 'QUOTE_REQUOTE_REQUIRED'; end if;
        if jsonb_typeof(p_reservation_lines)<>'array' then raise exception 'SALES_ORDER_RESERVATION_FAILED'; end if;
        select coalesce(sum((x->>'quantity')::numeric),0) into v_alloc_sum
        from jsonb_array_elements(p_reservation_lines) x
        where nullif(x->>'source_quotation_version_line_id','')::uuid=r.id
          and nullif(x->>'product_id','')::uuid=r.product_id
          and nullif(x->>'warehouse_id','')::uuid=r.warehouse_id;
        if v_alloc_sum<>r.quantity then raise exception 'SALES_ORDER_RESERVATION_FAILED'; end if;
      end if;
    end if;
  end loop;

  if v_stock_count>0 and (p_reservation_expires_at is null or p_reservation_expires_at<=now()) then raise exception 'SALES_ORDER_RESERVATION_FAILED'; end if;

  insert into sales.sales_orders(
    id,business_unit_id,legal_entity_id,party_id,customer_profile_id,accepted_quotation_version_id,seller_profile_id,
    order_number,commercial_mode,status,currency_code,subtotal,discount_amount,tax_amount,total,reservation_expires_at,idempotency_key,created_by,updated_by
  ) values(
    v_id,q.business_unit_id,p_legal_entity_id,q.party_id,q.customer_profile_id,v.id,q.seller_profile_id,
    p_order_number,v.commercial_mode,'DRAFT',v.currency_code,v.subtotal,v.discount_amount,v.tax_amount,v.total,p_reservation_expires_at,p_idempotency_key,v_actor,v_actor
  );

  insert into sales.sales_order_lines(
    sales_order_id,line_no,source_quotation_version_line_id,line_type,product_id,description_snapshot,quantity,warehouse_id,cost_snapshot,
    bp_assignment_id,bp_profile_version_id,price_level_id,bp_authorization_id,mathematical_price_snapshot,unit_price,discount_amount,
    tax_rate_snapshot,tax_amount,subtotal,total,fulfillment_status,metadata,created_by
  )
  select v_id,line_no,id,line_type,product_id,description_snapshot,quantity,warehouse_id,cost_snapshot,
         bp_assignment_id,bp_profile_version_id,price_level_id,bp_authorization_id,mathematical_price_snapshot,unit_price,discount_amount,
         tax_rate_snapshot,tax_amount,subtotal,total,'PENDING',metadata,v_actor
  from sales.quotation_version_lines where quotation_version_id=v.id order by line_no;

  if v_stock_count>0 then
    select coalesce(jsonb_agg(jsonb_build_object(
      'line_no',z.rn,'product_id',z.product_id,'warehouse_id',z.warehouse_id,'lot_id',z.lot_id,'serial_id',z.serial_id,'quantity',z.quantity
    ) order by z.rn),'[]'::jsonb)
    into v_inventory_lines
    from (
      select row_number() over() rn,
             nullif(x->>'product_id','')::uuid product_id,
             nullif(x->>'warehouse_id','')::uuid warehouse_id,
             nullif(x->>'lot_id','')::uuid lot_id,
             nullif(x->>'serial_id','')::uuid serial_id,
             (x->>'quantity')::numeric quantity
      from jsonb_array_elements(p_reservation_lines) x
    ) z;
    v_reservation:=inventory.create_reservation(
      q.business_unit_id,q.party_id,'TEMPORARY_SALE','SALES','SALES_ORDER',v_id,p_reservation_expires_at,
      'sales:order:reservation:'||p_idempotency_key,v_inventory_lines
    );
  end if;

  update sales.sales_orders set status='RESERVED',inventory_reservation_id=v_reservation,updated_at=now(),updated_by=v_actor,version_no=version_no+1 where id=v_id;
  update sales.quotations set status='CONVERTED',updated_at=now(),updated_by=v_actor,version_no=version_no+1 where id=q.id;

  perform audit.write_event('CREATE_SALES_ORDER','SALES','SALES_ORDER',v_id,null,jsonb_build_object('quotation_version_id',v.id,'order_number',p_order_number,'status','RESERVED','reservation_id',v_reservation),null,'INFO');
  perform sales.emit_event('sales.order.created.v1','SALES_ORDER',v_id,q.business_unit_id,p_idempotency_key,jsonb_build_object('sales_order_id',v_id,'quotation_version_id',v.id,'order_number',p_order_number,'total',v.total));
  perform sales.emit_event('sales.order.reserved.v1','SALES_ORDER',v_id,q.business_unit_id,p_idempotency_key,jsonb_build_object('sales_order_id',v_id,'inventory_reservation_id',v_reservation,'reservation_expires_at',p_reservation_expires_at));
  update events.idempotency_keys set state='COMPLETED',response_status=201,response_ref=v_id::text,response_body=jsonb_build_object('sales_order_id',v_id),completed_at=now()
   where scope='sales:create_order:'||q.business_unit_id::text and idempotency_key=p_idempotency_key;
  return v_id;
end $$;

create or replace function sales.confirm_order(p_sales_order_id uuid)
returns uuid language plpgsql security definer set search_path=''
as $$
declare o sales.sales_orders%rowtype; r inventory.reservations%rowtype; v_actor uuid:=iam.current_actor_user_id(); begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into o from sales.sales_orders where id=p_sales_order_id for update;
  if o.id is null then raise exception 'NOT_FOUND'; end if;
  if o.status='CONFIRMED' then return o.id; end if;
  if o.status<>'RESERVED' then raise exception 'SALES_ORDER_INVALID_STATE'; end if;
  if not iam.has_permission('SALES.ORDERS.CONFIRM',o.legal_entity_id,o.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if o.inventory_reservation_id is not null then
    select * into r from inventory.reservations where id=o.inventory_reservation_id;
    if r.id is null or r.status<>'ACTIVE' or (r.expires_at is not null and r.expires_at<=now()) then raise exception 'RESERVATION_EXPIRED'; end if;
  end if;
  -- Confirmation is intentionally dependency-gated. Billing/Credit/Layaway/External Financing
  -- own their states and will replace this strict gate additively when those SoRs exist.
  raise exception 'SALES_ORDER_CONFIRMATION_DEPENDENCY_PENDING';
end $$;

create or replace function sales.cancel_order(p_sales_order_id uuid,p_reason text)
returns uuid language plpgsql security definer set search_path=''
as $$
declare o sales.sales_orders%rowtype; r inventory.reservations%rowtype; v_actor uuid:=iam.current_actor_user_id(); begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into o from sales.sales_orders where id=p_sales_order_id for update;
  if o.id is null then raise exception 'NOT_FOUND'; end if;
  if o.status='CANCELLED' then return o.id; end if;
  if o.status not in ('DRAFT','RESERVED','CONFIRMED') then raise exception 'SALES_ORDER_INVALID_STATE'; end if;
  if not iam.has_permission('SALES.ORDERS.CANCEL',o.legal_entity_id,o.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  if p_reason is null or btrim(p_reason)='' then raise exception 'VALIDATION_ERROR: cancel_reason'; end if;
  if o.status='CONFIRMED' and (o.credit_application_ref is not null or o.external_financing_request_id is not null or o.layaway_contract_id is not null) then raise exception 'SALES_ORDER_INVALID_STATE'; end if;
  if o.inventory_reservation_id is not null then
    select * into r from inventory.reservations where id=o.inventory_reservation_id for update;
    if r.id is not null and r.status='ACTIVE' then perform inventory.transition_reservation(r.id,'CANCEL',r.version_no,p_reason); end if;
  end if;
  update sales.sales_orders set status='CANCELLED',cancelled_at=now(),cancelled_by=v_actor,cancel_reason=p_reason,updated_at=now(),updated_by=v_actor,version_no=version_no+1 where id=o.id;
  perform audit.write_event('CANCEL_SALES_ORDER','SALES','SALES_ORDER',o.id,jsonb_build_object('status',o.status),jsonb_build_object('status','CANCELLED'),p_reason,'WARN');
  perform sales.emit_event('sales.order.cancelled.v1','SALES_ORDER',o.id,o.business_unit_id,'sales:order:cancel:'||o.id::text,jsonb_build_object('sales_order_id',o.id,'reason',p_reason));
  return o.id;
end $$;

create or replace function sales.expire_order(p_sales_order_id uuid,p_expected_version_no integer)
returns uuid language plpgsql security definer set search_path=''
as $$
declare o sales.sales_orders%rowtype; r inventory.reservations%rowtype; v_actor uuid:=iam.current_actor_user_id(); begin
  select * into o from sales.sales_orders where id=p_sales_order_id for update;
  if o.id is null then raise exception 'NOT_FOUND'; end if;
  if o.status='EXPIRED' then return o.id; end if;
  if o.version_no<>p_expected_version_no then raise exception 'CONCURRENCY_CONFLICT'; end if;
  if o.status not in ('DRAFT','RESERVED') then raise exception 'SALES_ORDER_INVALID_STATE'; end if;
  if session_user<>'app_worker' then
    if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
    if not iam.has_permission('SALES.ORDERS.EXPIRE',o.legal_entity_id,o.business_unit_id,null) then raise exception 'PERMISSION_DENIED'; end if;
  end if;
  if o.reservation_expires_at is null or o.reservation_expires_at>now() then raise exception 'RESERVATION_NOT_EXPIRED'; end if;
  if o.inventory_reservation_id is not null then
    select * into r from inventory.reservations where id=o.inventory_reservation_id for update;
    if r.id is not null and r.status='ACTIVE' then perform inventory.transition_reservation(r.id,'EXPIRE',r.version_no,'Sales Order reservation expired'); end if;
  end if;
  update sales.sales_orders set status='EXPIRED',updated_at=now(),updated_by=v_actor,version_no=version_no+1 where id=o.id;
  perform audit.write_event('EXPIRE_SALES_ORDER','SALES','SALES_ORDER',o.id,jsonb_build_object('status',o.status),jsonb_build_object('status','EXPIRED'),null,'INFO');
  perform sales.emit_event('sales.order.expired.v1','SALES_ORDER',o.id,o.business_unit_id,'sales:order:expire:'||o.id::text,jsonb_build_object('sales_order_id',o.id));
  return o.id;
end $$;

revoke all on function sales.create_order_from_quotation_version(uuid,uuid,text,timestamptz,jsonb,text) from public,anon,authenticated;
revoke all on function sales.confirm_order(uuid) from public,anon,authenticated;
revoke all on function sales.cancel_order(uuid,text) from public,anon,authenticated;
revoke all on function sales.expire_order(uuid,integer) from public,anon,authenticated;
grant execute on function sales.create_order_from_quotation_version(uuid,uuid,text,timestamptz,jsonb,text) to app_api;
grant execute on function sales.confirm_order(uuid) to app_api;
grant execute on function sales.cancel_order(uuid,text) to app_api;
grant execute on function sales.expire_order(uuid,integer) to app_api,app_worker;
