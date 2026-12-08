-- Reconcile D3-01 transition wrappers with DEV runtime: return resulting version_no.
create or replace function api.inventory_desktop_transition_transfer(p_transfer_id uuid,p_action text,p_expected_version_no bigint,p_reason text default null)
returns jsonb language plpgsql security definer set search_path=''
as $$ declare v_bu uuid; v_version bigint; begin
 if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
 select business_unit_id into v_bu from inventory.transfer_orders where id=p_transfer_id;
 if v_bu is null or not iam.has_permission('INVENTORY.MOVE',null,v_bu,null) then raise exception 'PERMISSION_DENIED'; end if;
 v_version:=inventory.transition_transfer_order(p_transfer_id,p_action,p_expected_version_no,p_reason);
 return jsonb_build_object('transfer_id',p_transfer_id,'action',p_action,'version_no',v_version);
end $$;

create or replace function api.inventory_desktop_transition_count(p_stock_count_id uuid,p_action text,p_expected_version_no bigint,p_reason text default null)
returns jsonb language plpgsql security definer set search_path=''
as $$ declare v_bu uuid; v_version bigint; begin
 if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
 select w.business_unit_id into v_bu from inventory.stock_counts c join inventory.warehouses w on w.id=c.warehouse_id where c.id=p_stock_count_id;
 if v_bu is null or not iam.has_permission('INVENTORY.MANAGE',null,v_bu,null) then raise exception 'PERMISSION_DENIED'; end if;
 v_version:=inventory.transition_stock_count(p_stock_count_id,p_action,p_expected_version_no,p_reason);
 return jsonb_build_object('stock_count_id',p_stock_count_id,'action',p_action,'version_no',v_version);
end $$;

revoke all on function api.inventory_desktop_transition_transfer(uuid,text,bigint,text) from public,anon;
revoke all on function api.inventory_desktop_transition_count(uuid,text,bigint,text) from public,anon;
grant execute on function api.inventory_desktop_transition_transfer(uuid,text,bigint,text) to authenticated;
grant execute on function api.inventory_desktop_transition_count(uuid,text,bigint,text) to authenticated;
