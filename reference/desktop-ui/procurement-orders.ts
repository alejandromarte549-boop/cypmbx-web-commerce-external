import type { SupabaseClient } from '@supabase/supabase-js'
import type { OperatorContext } from './context'
import { toast } from './ui'
import './inventory.css'

export type ProcurementDesktopView = 'orders' | 'receipts' | 'intelligence'

type Supplier = { supplier_id:string; display_name:string; supplier_code:string; status:string; default_payment_mode:string }
type Warehouse = { warehouse_id:string; code:string; name:string; status:string; allows_receipts:boolean }
type Product = { product_id:string; sku:string; name:string; status:string }
type OrderRow = { purchase_order_id:string; order_number:string; order_date:string; expected_date:string|null; supplier_id:string; supplier_name:string; warehouse_id:string; warehouse_name:string; payment_mode:string; status:string; currency_code:string; subtotal:number; discount_amount:number; tax_amount:number; total:number; received_qty:number; ordered_qty:number; version_no:number }
type OrderLine = { purchase_order_line_id:string; line_no:number; product_id:string; sku:string; product_name:string; quantity_ordered:number; quantity_received:number; quantity_pending:number; unit_cost:number; discount_amount:number; tax_amount:number; promised_lead_days:number|null }
type OrderDetail = OrderRow & { legal_entity_id:string; business_unit_id:string; lines:OrderLine[] }
type ReceiptRow = { goods_receipt_id:string; receipt_number:string; status:string; received_at:string; confirmed_at:string|null; purchase_order_id:string; order_number:string; supplier_name:string; warehouse_name:string; line_count:number; quantity_received:number; inventory_movement_id:string|null; version_no:number }
type PurchaseInsight = {
  product_id:string; sku:string; product_name:string; available_qty:number; units_sold_lookback:number;
  current_cost:number; last_received_cost:number|null; current_supplier_cost:number|null; viable_cost:number|null;
  recommended_supplier_id:string|null; supplier_name:string|null; lead_time_days:number|null;
  recommendation_type:string; recommended_qty:number; reason:string;
}
type AuditRow = { audit_id:string; event_kind:string; occurred_at:string; actor_name:string; domain:string; entity_type:string; entity_id:string|null; action:string; severity:string; result:string|null; reason:string|null; changed_fields:string[] }

const esc = (v:unknown) => String(v ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]!))
const money = (v:unknown) => new Intl.NumberFormat('es-DO',{style:'currency',currency:'DOP'}).format(Number(v ?? 0))
const fmt = (v:unknown) => v ? new Intl.DateTimeFormat('es-DO',{dateStyle:'medium'}).format(new Date(String(v))) : '—'
const modeLabel = (v:string) => ({CASH:'Contado',CREDIT:'Crédito',CONSIGNMENT:'Consignación'} as Record<string,string>)[v] ?? v
const errorText = (e:unknown) => {
  if (e instanceof Error && e.message) return e.message
  if (typeof e === 'string') return e
  if (e && typeof e === 'object' && 'message' in e) return String((e as {message:unknown}).message)
  return 'No fue posible completar la operación.'
}
const makeKey = (prefix:string) => prefix + '-' + Date.now() + '-' + Math.random().toString(36).slice(2,10)

export async function renderProcurementOperations(root:HTMLElement, client:SupabaseClient, context:OperatorContext, initialView:ProcurementDesktopView='orders') {
  const cyp = context.businessUnits.find(unit => unit.code === 'CYP')
  if (!cyp) throw new Error('Sin acceso a CYP Comercial.')
  const cypUnit = cyp
  if (!context.permissionCodes.has('PROCUREMENT.READ')) throw new Error('Permiso requerido: PROCUREMENT.READ')
  const canOrder = context.permissionCodes.has('PROCUREMENT.ORDER')
  const canApprove = context.permissionCodes.has('PROCUREMENT.APPROVE')
  const canReceive = context.permissionCodes.has('PROCUREMENT.RECEIVE')
  const canAudit = context.permissionCodes.has('AUDIT.READ')
  const canPurchaseIntelligence = canOrder && context.permissionCodes.has('BP.PROCUREMENT_INTELLIGENCE.READ') && context.permissionCodes.has('BP.COSTS.READ')
  let view:ProcurementDesktopView = initialView
  let status = ''
  let search = ''
  let suppliers:Supplier[] = []
  let warehouses:Warehouse[] = []
  let products:Product[] = []

  async function rpc<T>(name:string,args:Record<string,unknown>={}):Promise<T>{
    const {data,error}=await client.schema('api').rpc(name,args)
    if(error) throw new Error(errorText(error))
    return data as T
  }

  async function preload(){
    const result = await Promise.all([
      rpc<Supplier[]>('procurement_desktop_suppliers',{p_business_unit_id:cypUnit.id,p_search:null,p_status:'ACTIVE',p_limit:500,p_offset:0}),
      rpc<Warehouse[]>('inventory_desktop_warehouses',{p_business_unit_id:cypUnit.id}),
      rpc<Product[]>('inventory_desktop_products',{p_business_unit_id:cypUnit.id,p_search:null,p_limit:1000,p_offset:0})
    ])
    suppliers = result[0] || []
    warehouses = (result[1] || []).filter(x => x.status === 'ACTIVE' && x.allows_receipts)
    products = (result[2] || []).filter(x => x.status === 'ACTIVE')
  }

  root.innerHTML =
    '<div class="inventory-shell inventory-screen">' +
      '<div class="cyp-page-heading"><div><div class="cyp-page-heading__title"><span class="cyp-page-heading__slash"></span><h2>Compras y Recepciones</h2></div>' +
      '<p>Órdenes, aprobación y entrada física de inventario con trazabilidad.</p></div><div class="inventory-context-chip">CYP Comercial</div></div>' +
      '<div class="inventory-toolbar">' +
        '<button type="button" class="cyp-button cyp-button--secondary" data-proc-view="orders">Órdenes</button>' +
        '<button type="button" class="cyp-button cyp-button--secondary" data-proc-view="receipts">Recepciones</button>' +
        (canPurchaseIntelligence?'<button type="button" class="cyp-button cyp-button--secondary" data-proc-view="intelligence">Inteligencia</button>':'') +
        '<span style="flex:1"></span><button type="button" class="cyp-button cyp-button--secondary" data-refresh>Actualizar</button>' +
        (canOrder ? '<button type="button" class="cyp-button cyp-button--operational" data-new-order>Nueva orden</button>' : '') +
      '</div><div class="inventory-content" data-content></div></div>'

  const content = root.querySelector<HTMLElement>('[data-content]')!

  function closeModal(){ document.querySelector('[data-proc-modal]')?.remove() }
  function openModal(title:string, body:string){
    closeModal()
    const el=document.createElement('div')
    el.className='inventory-modal-backdrop'
    el.dataset.procModal='true'
    el.innerHTML='<section class="inventory-modal inventory-modal--wide" role="dialog" aria-modal="true">' +
      '<div class="inventory-modal__head"><div><p class="eyebrow">CYP COMERCIAL · COMPRAS</p><h3>'+esc(title)+'</h3></div><button class="inventory-modal__close" data-close>×</button></div>' +
      body + '</section>'
    document.body.append(el)
    el.querySelectorAll<HTMLElement>('[data-close]').forEach(x=>x.addEventListener('click',closeModal))
    el.addEventListener('click',e=>{ if(e.target===el) closeModal() })
    return el
  }

  function setActive(){
    root.querySelectorAll<HTMLElement>('[data-proc-view]').forEach(x=>x.classList.toggle('cyp-button--primary',x.dataset.procView===view))
  }

  async function loadOrders(){
    const rows=await rpc<OrderRow[]>('procurement_desktop_orders',{p_business_unit_id:cypUnit.id,p_status:status||null,p_limit:300,p_offset:0})
    const term=search.trim().toLowerCase()
    const visible=term?rows.filter(r=>
      r.order_number.toLowerCase().includes(term)||
      r.supplier_name.toLowerCase().includes(term)||
      r.warehouse_name.toLowerCase().includes(term)||
      r.status.toLowerCase().includes(term)
    ):rows
    content.innerHTML =
      '<div class="inventory-toolbar"><input class="cyp-input" data-search value="'+esc(search)+'" placeholder="Buscar orden, proveedor o almacén" />' +
      '<select data-status><option value="">Todos los estados</option>' +
      ['DRAFT','SUBMITTED','APPROVED','PARTIALLY_RECEIVED','RECEIVED','CANCELLED','CLOSED'].map(s=>'<option value="'+s+'" '+(s===status?'selected':'')+'>'+s+'</option>').join('') +
      '</select></div>' +
      (visible.length ? '<div class="cyp-table-wrap"><table class="inventory-table"><thead><tr><th>Orden</th><th>Proveedor</th><th>Fecha</th><th>Modalidad</th><th>Estado</th><th>Recibido</th><th>Total</th><th></th></tr></thead><tbody>' +
      visible.map(r=>'<tr><td><strong>'+esc(r.order_number)+'</strong><div class="inventory-cell-note">'+esc(r.warehouse_name)+'</div></td><td>'+esc(r.supplier_name)+'</td><td>'+fmt(r.order_date)+'</td><td>'+esc(modeLabel(r.payment_mode))+'</td><td>'+esc(r.status)+'</td><td>'+esc(r.received_qty)+' / '+esc(r.ordered_qty)+'</td><td>'+money(r.total)+'</td><td><button class="inventory-text-action" data-order="'+esc(r.purchase_order_id)+'">Abrir</button></td></tr>').join('') +
      '</tbody></table></div>' : '<div class="inventory-empty"><strong>Sin órdenes que coincidan.</strong></div>')
    content.querySelector<HTMLInputElement>('[data-search]')?.addEventListener('input',e=>{search=(e.currentTarget as HTMLInputElement).value;void loadOrders()})
    content.querySelector<HTMLSelectElement>('[data-status]')?.addEventListener('change',e=>{status=(e.currentTarget as HTMLSelectElement).value;void loadOrders()})
    content.querySelectorAll<HTMLButtonElement>('[data-order]').forEach(b=>b.addEventListener('click',()=>void openOrder(b.dataset.order!)))
  }

  async function loadReceipts(){
    const rows=await rpc<ReceiptRow[]>('procurement_desktop_receipts',{p_business_unit_id:cypUnit.id,p_limit:300,p_offset:0})
    const term=search.trim().toLowerCase()
    const visible=term?rows.filter(r=>
      r.receipt_number.toLowerCase().includes(term)||
      r.order_number.toLowerCase().includes(term)||
      r.supplier_name.toLowerCase().includes(term)||
      r.warehouse_name.toLowerCase().includes(term)||
      r.status.toLowerCase().includes(term)
    ):rows
    content.innerHTML = '<div class="inventory-toolbar"><input class="cyp-input" data-search value="'+esc(search)+'" placeholder="Buscar recepción, orden o proveedor" /></div>' +
      (visible.length ? '<div class="cyp-table-wrap"><table class="inventory-table"><thead><tr><th>Recepción</th><th>Orden</th><th>Proveedor</th><th>Almacén</th><th>Estado</th><th>Cantidad</th><th>Fecha</th><th></th></tr></thead><tbody>' +
      visible.map(r=>'<tr><td><strong>'+esc(r.receipt_number)+'</strong></td><td>'+esc(r.order_number)+'</td><td>'+esc(r.supplier_name)+'</td><td>'+esc(r.warehouse_name)+'</td><td>'+esc(r.status)+'</td><td>'+esc(r.quantity_received)+'</td><td>'+fmt(r.received_at)+'</td><td><div style="display:flex;gap:8px;flex-wrap:wrap"><button class="inventory-text-action" data-open-order="'+esc(r.purchase_order_id)+'">Abrir orden</button>'+(canReceive&&r.status==='DRAFT'?'<button class="inventory-text-action" data-confirm="'+esc(r.goods_receipt_id)+'">Confirmar</button>':'')+'</div></td></tr>').join('') +
      '</tbody></table></div>' : '<div class="inventory-empty"><strong>Sin recepciones que coincidan.</strong></div>')
    content.querySelector<HTMLInputElement>('[data-search]')?.addEventListener('input',e=>{search=(e.currentTarget as HTMLInputElement).value;void loadReceipts()})
    content.querySelectorAll<HTMLButtonElement>('[data-open-order]').forEach(b=>b.addEventListener('click',()=>void openOrder(b.dataset.openOrder!)))
    content.querySelectorAll<HTMLButtonElement>('[data-confirm]').forEach(b=>b.addEventListener('click',()=>void confirmReceipt(b.dataset.confirm!)))
  }

  async function refresh(){
    setActive()
    content.innerHTML='<div class="inventory-loading">Cargando…</div>'
    try{
      if(view==='orders') await loadOrders()
      else if(view==='receipts') await loadReceipts()
      else await loadIntelligence()
    }
    catch(e){ content.innerHTML='<div class="cyp-alert cyp-alert--critical"><strong>Error.</strong><div>'+esc(errorText(e))+'</div></div>' }
  }

  async function executeAction(id:string, action:string, reason:string|null, modal:HTMLElement){
    try{
      await rpc('procurement_desktop_order_action',{p_purchase_order_id:id,p_action:action,p_reason:reason})
      toast('Orden actualizada.','success');closeModal();await refresh()
    }catch(e){ modal.querySelector<HTMLElement>('[data-error]')!.textContent=errorText(e) }
  }

  function runAction(id:string, action:string, modal:HTMLElement){
    if(!['APPROVE','REJECT','CANCEL'].includes(action)){
      void executeAction(id,action,null,modal)
      return
    }
    const approval=action==='APPROVE'
    const label=approval?'Aprobar orden':action==='REJECT'?'Rechazar orden':'Cancelar orden'
    const reasonModal=openModal(label,
      '<form data-reason-form><div class="inventory-modal__body"><div class="inventory-action-note">'+
      (approval?'Confirme expresamente la aprobación. La orden quedará autorizada para recepción.':'La decisión quedará registrada en auditoría.')+
      '</div><label class="inventory-form-full">Motivo '+(approval?'(opcional)':'*')+
      '<textarea class="cyp-input" name="reason" rows="4" maxlength="1000" '+(approval?'':'required')+'></textarea></label>'+
      '<p class="form-error" data-error></p></div><div class="inventory-modal__actions">'+
      '<button type="button" class="cyp-button cyp-button--secondary" data-close>Volver</button>'+
      '<button type="submit" class="cyp-button cyp-button--primary">'+esc(label)+'</button></div></form>')
    reasonModal.querySelector<HTMLFormElement>('[data-reason-form]')?.addEventListener('submit',async e=>{
      e.preventDefault()
      const form=e.currentTarget as HTMLFormElement
      const reason=String(new FormData(form).get('reason')??'').trim()
      const error=reasonModal.querySelector<HTMLElement>('[data-error]')!
      if(!approval&&!reason){error.textContent='El motivo es obligatorio.';return}
      const button=form.querySelector<HTMLButtonElement>('button[type="submit"]')!
      button.disabled=true
      await executeAction(id,action,reason||null,reasonModal)
      button.disabled=false
    })
  }

  async function openOrder(id:string){
    try{
      const d=await rpc<OrderDetail>('procurement_desktop_order_detail',{p_purchase_order_id:id})
      const lines=d.lines||[]
      const history=canAudit
        ?((await rpc<AuditRow[]>('audit_visible_list',{p_business_unit_id:cypUnit.id,p_domain:'PROCUREMENT',p_action:null,p_entity_id:id,p_limit:100,p_offset:0}))||[])
        :[]
      let actions=''
      if(canOrder&&d.status==='DRAFT')actions+='<button class="cyp-button cyp-button--primary" data-action="SUBMIT">Enviar</button>'
      if(canApprove&&d.status==='SUBMITTED')actions+='<button class="cyp-button cyp-button--primary" data-action="APPROVE">Aprobar</button><button class="cyp-button cyp-button--secondary" data-action="REJECT">Rechazar</button>'
      if(canOrder&&['DRAFT','SUBMITTED','APPROVED'].includes(d.status))actions+='<button class="cyp-button cyp-button--secondary" data-action="CANCEL">Cancelar</button>'
      if(canReceive&&['APPROVED','PARTIALLY_RECEIVED'].includes(d.status))actions+='<button class="cyp-button cyp-button--operational" data-receive>Registrar recepción</button>'
      if(canOrder&&d.status==='RECEIVED')actions+='<button class="cyp-button cyp-button--secondary" data-action="CLOSE">Cerrar orden</button>'
      const modal=openModal('Orden '+d.order_number,
        '<div class="inventory-modal__body"><div class="inventory-action-note"><strong>'+esc(d.supplier_name)+'</strong> · '+esc(d.warehouse_name)+' · '+esc(d.status)+' · '+money(d.total)+'</div>' +
        '<div class="cyp-table-wrap"><table class="inventory-table"><thead><tr><th>Producto</th><th>Pedido</th><th>Recibido</th><th>Pendiente</th><th>Costo</th></tr></thead><tbody>' +
        lines.map(l=>'<tr><td>'+esc(l.sku)+' · '+esc(l.product_name)+'</td><td>'+esc(l.quantity_ordered)+'</td><td>'+esc(l.quantity_received)+'</td><td>'+esc(l.quantity_pending)+'</td><td>'+money(l.unit_cost)+'</td></tr>').join('') +
        '</tbody></table></div>' +
        (canAudit?'<div class="inventory-action-note"><strong>Historial de la orden</strong></div>' +
          (history.length?'<div class="cyp-table-wrap"><table class="inventory-table"><thead><tr><th>Fecha</th><th>Actor</th><th>Acción</th><th>Resultado</th><th>Motivo</th></tr></thead><tbody>' +
          history.map(h=>'<tr><td>'+esc(fmt(h.occurred_at))+'</td><td>'+esc(h.actor_name||'Sistema')+'</td><td>'+esc(h.action)+'</td><td>'+esc(h.result||h.severity||'—')+'</td><td>'+esc(h.reason||'—')+'</td></tr>').join('') +
          '</tbody></table></div>':'<div class="inventory-empty"><strong>Sin eventos auditables.</strong></div>'):'') +
        '<p class="form-error" data-error></p></div><div class="inventory-modal__actions">'+actions+'<button class="cyp-button cyp-button--secondary" data-close>Cerrar</button></div>')
      modal.querySelectorAll<HTMLButtonElement>('[data-action]').forEach(b=>b.addEventListener('click',()=>void runAction(id,b.dataset.action!,modal)))
      modal.querySelector<HTMLButtonElement>('[data-receive]')?.addEventListener('click',()=>openReceipt(d))
    }catch(e){toast(errorText(e),'error')}
  }

  function productOptions(){
    return products.map(p=>'<option value="'+esc(p.product_id)+'">'+esc(p.sku)+' · '+esc(p.name)+'</option>').join('')
  }
  function addOrderLine(container:HTMLElement, removable:boolean, preset?:{product_id?:string;qty?:number;cost?:number|null;lead?:number|null;metadata?:Record<string,unknown>}){
    const row=document.createElement('div')
    row.className='inventory-form-grid'
    row.dataset.orderLine='true'
    if(preset?.metadata) row.dataset.sourceMetadata=JSON.stringify(preset.metadata)
    row.innerHTML='<label class="inventory-form-full">Producto<select class="cyp-select" name="product">'+productOptions()+'</select></label>' +
      '<label>Cantidad<input class="cyp-input" name="qty" type="number" min="0.000001" step="0.000001" value="'+esc(preset?.qty??1)+'"/></label>' +
      '<label>Costo unitario<input class="cyp-input" name="cost" type="number" min="0" step="0.01" value="'+esc(preset?.cost??0)+'"/></label>' +
      '<label>ITBIS línea<input class="cyp-input" name="tax" type="number" min="0" step="0.01" value="0"/></label>' +
      '<label>Lead time<input class="cyp-input" name="lead" type="number" min="0" step="1" value="'+esc(preset?.lead??'')+'"/></label>' +
      (removable?'<button type="button" class="inventory-text-action" data-remove>Eliminar línea</button>':'')
    if(preset?.product_id) row.querySelector<HTMLSelectElement>('[name="product"]')!.value=preset.product_id
    row.querySelector('[data-remove]')?.addEventListener('click',()=>row.remove())
    container.append(row)
  }

  function newOrder(preset?:PurchaseInsight){
    if(!suppliers.length||!warehouses.length||!products.length){toast('Se requiere proveedor, almacén y producto activo.','error');return}
    const modal=openModal('Nueva orden',
      '<form data-form><div class="inventory-modal__body"><div class="inventory-form-grid">' +
      '<label>Orden *<input class="cyp-input" name="order" required/></label>' +
      '<label>Fecha *<input class="cyp-input" name="date" type="date" required value="'+new Date().toISOString().slice(0,10)+'"/></label>' +
      '<label>Fecha esperada<input class="cyp-input" name="expected" type="date"/></label>' +
      '<label>Proveedor<select class="cyp-select" name="supplier">'+suppliers.map(s=>'<option value="'+esc(s.supplier_id)+'" data-mode="'+esc(s.default_payment_mode)+'">'+esc(s.supplier_code)+' · '+esc(s.display_name)+'</option>').join('')+'</select></label>' +
      '<label>Almacén<select class="cyp-select" name="warehouse">'+warehouses.map(w=>'<option value="'+esc(w.warehouse_id)+'">'+esc(w.code)+' · '+esc(w.name)+'</option>').join('')+'</select></label>' +
      '<label>Modalidad<select class="cyp-select" name="mode"><option value="CASH">Contado</option><option value="CREDIT">Crédito</option><option value="CONSIGNMENT">Consignación</option></select></label>' +
      '</div><div data-lines></div><button type="button" class="inventory-text-action" data-add>+ Agregar línea</button><p class="form-error" data-error></p></div>' +
      '<div class="inventory-modal__actions"><button type="button" class="cyp-button cyp-button--secondary" data-close>Cancelar</button><button type="submit" class="cyp-button cyp-button--primary">Crear orden</button></div></form>')
    const lines=modal.querySelector<HTMLElement>('[data-lines]')!
    addOrderLine(lines,false,preset?{
      product_id:preset.product_id,
      qty:Number(preset.recommended_qty||1),
      cost:preset.current_supplier_cost,
      lead:preset.lead_time_days,
      metadata:{
        source:'BP_PURCHASE_INTELLIGENCE',
        recommendation_type:preset.recommendation_type,
        recommended_qty:preset.recommended_qty,
        viable_cost:preset.viable_cost,
        reason:preset.reason
      }
    }:undefined)
    modal.querySelector('[data-add]')?.addEventListener('click',()=>addOrderLine(lines,true))
    const supplier=modal.querySelector<HTMLSelectElement>('[name="supplier"]')!
    const payment=modal.querySelector<HTMLSelectElement>('[name="mode"]')!
    if(preset?.recommended_supplier_id && suppliers.some(s=>s.supplier_id===preset.recommended_supplier_id)) supplier.value=preset.recommended_supplier_id
    const syncMode=()=>{payment.value=supplier.selectedOptions[0]?.dataset.mode||'CASH'}
    supplier.addEventListener('change',syncMode);syncMode()
    modal.querySelector<HTMLFormElement>('[data-form]')!.addEventListener('submit',async e=>{
      e.preventDefault()
      const form=e.currentTarget as HTMLFormElement
      const fd=new FormData(form)
      const payload=[...modal.querySelectorAll<HTMLElement>('[data-order-line]')].map((row,i)=>({
        line_no:i+1,
        product_id:row.querySelector<HTMLSelectElement>('[name="product"]')!.value,
        quantity_ordered:Number(row.querySelector<HTMLInputElement>('[name="qty"]')!.value),
        unit_cost:Number(row.querySelector<HTMLInputElement>('[name="cost"]')!.value),
        discount_amount:0,
        tax_amount:Number(row.querySelector<HTMLInputElement>('[name="tax"]')!.value||0),
        promised_lead_days:row.querySelector<HTMLInputElement>('[name="lead"]')!.value?Number(row.querySelector<HTMLInputElement>('[name="lead"]')!.value):null,
        metadata:row.dataset.sourceMetadata?JSON.parse(row.dataset.sourceMetadata):{}
      }))
      if(payload.some(x=>x.quantity_ordered<=0||x.unit_cost<0)){modal.querySelector<HTMLElement>('[data-error]')!.textContent='Revisa cantidades y costos.';return}
      try{
        await rpc('procurement_desktop_order_create',{
          p_legal_entity_id:cypUnit.legal_entity_id,p_business_unit_id:cypUnit.id,p_supplier_id:String(fd.get('supplier')),
          p_destination_warehouse_id:String(fd.get('warehouse')),p_order_number:String(fd.get('order')).trim(),
          p_order_date:String(fd.get('date')),p_expected_date:String(fd.get('expected')||'')||null,
          p_currency_code:cypUnit.default_currency_code||'DOP',p_payment_mode:String(fd.get('mode')),
          p_idempotency_key:makeKey('PO'),p_lines:payload,p_source_recommendation_id:null
        })
        toast('Orden creada.','success');closeModal();view='orders';await refresh()
      }catch(err){modal.querySelector<HTMLElement>('[data-error]')!.textContent=errorText(err)}
    })
  }

  function openReceipt(order:OrderDetail){
    closeModal()
    const pending=(order.lines||[]).filter(l=>Number(l.quantity_pending)>0)
    if(!pending.length){toast('No hay cantidades pendientes.','error');return}
    const modal=openModal('Recepción · '+order.order_number,
      '<form data-form><div class="inventory-modal__body"><div class="inventory-form-grid"><label>Recepción *<input class="cyp-input" name="number" required/></label>' +
      '<label class="inventory-form-full">Notas<textarea class="cyp-input" name="notes" rows="2"></textarea></label></div>' +
      '<div class="cyp-table-wrap"><table class="inventory-table"><thead><tr><th>Producto</th><th>Pendiente</th><th>Recibir</th></tr></thead><tbody>' +
      pending.map(l=>'<tr data-line="'+esc(l.purchase_order_line_id)+'"><td>'+esc(l.sku)+' · '+esc(l.product_name)+'</td><td>'+esc(l.quantity_pending)+'</td><td><input class="cyp-input" name="qty" type="number" min="0" max="'+esc(l.quantity_pending)+'" step="0.000001" value="'+esc(l.quantity_pending)+'"/></td></tr>').join('') +
      '</tbody></table></div><p class="form-error" data-error></p></div><div class="inventory-modal__actions"><button type="button" class="cyp-button cyp-button--secondary" data-close>Cancelar</button><button type="submit" class="cyp-button cyp-button--primary">Crear recepción</button></div></form>')
    modal.querySelector<HTMLFormElement>('[data-form]')!.addEventListener('submit',async e=>{
      e.preventDefault();const fd=new FormData(e.currentTarget as HTMLFormElement)
      const lines=[...modal.querySelectorAll<HTMLElement>('[data-line]')].map((row,i)=>({purchase_order_line_id:row.dataset.line,quantity_received:Number(row.querySelector<HTMLInputElement>('[name="qty"]')!.value),line_no:i+1,metadata:{}})).filter(x=>x.quantity_received>0)
      if(!lines.length){modal.querySelector<HTMLElement>('[data-error]')!.textContent='Indica una cantidad.';return}
      try{
        await rpc('procurement_desktop_receipt_create',{p_purchase_order_id:order.purchase_order_id,p_receipt_number:String(fd.get('number')).trim(),p_idempotency_key:makeKey('GR'),p_lines:lines,p_notes:String(fd.get('notes')||'').trim()||null})
        toast('Recepción creada en borrador.','success');closeModal();view='receipts';await refresh()
      }catch(err){modal.querySelector<HTMLElement>('[data-error]')!.textContent=errorText(err)}
    })
  }

  async function loadIntelligence(){
    if(!canPurchaseIntelligence){
      content.innerHTML='<div class="cyp-alert cyp-alert--critical"><strong>Sin permiso.</strong><div>Se requiere inteligencia de compras y lectura de costos.</div></div>'
      return
    }
    const rows=(await rpc<PurchaseInsight[]>('bp_purchase_dashboard',{p_business_unit_id:cypUnit.id,p_limit:500}))||[]
    const actionable=rows.filter(r=>['REPOSICION_PRIORITARIA','NORMAL'].includes(r.recommendation_type)&&Number(r.recommended_qty)>0)
    content.innerHTML=actionable.length
      ?'<div class="cyp-table-wrap"><table class="inventory-table"><thead><tr><th>Producto</th><th>Disponible</th><th>Ventas</th><th>Recomendación</th><th>Cantidad</th><th>Proveedor</th><th>Costo proveedor</th><th>Costo viable</th><th></th></tr></thead><tbody>'+
        actionable.map(r=>'<tr><td><strong>'+esc(r.sku)+'</strong><div class="inventory-cell-note">'+esc(r.product_name)+'</div></td><td>'+esc(r.available_qty)+'</td><td>'+esc(r.units_sold_lookback)+'</td><td>'+esc(r.recommendation_type)+'<div class="inventory-cell-note">'+esc(r.reason)+'</div></td><td>'+esc(r.recommended_qty)+'</td><td>'+esc(r.supplier_name||'Sin proveedor sugerido')+'</td><td>'+(r.current_supplier_cost==null?'—':money(r.current_supplier_cost))+'</td><td>'+(r.viable_cost==null?'—':money(r.viable_cost))+'</td><td><button class="inventory-text-action" data-create-from-intelligence="'+esc(r.product_id)+'">Crear orden</button></td></tr>').join('')+
        '</tbody></table></div>'
      :'<div class="inventory-empty"><strong>Sin recomendaciones accionables.</strong><div>La inteligencia no propone reposición prioritaria o normal en este momento.</div></div>'
    const map=new Map(actionable.map(r=>[r.product_id,r]))
    content.querySelectorAll<HTMLButtonElement>('[data-create-from-intelligence]').forEach(b=>b.addEventListener('click',()=>{
      const row=map.get(b.dataset.createFromIntelligence!)
      if(row)newOrder(row)
    }))
  }

  async function confirmReceipt(id:string){
    try{
      const opKey=makeKey('REC')
      await rpc('procurement_desktop_receipt_confirm',{p_goods_receipt_id:id,p_movement_number:opKey,p_idempotency_key:opKey})
      toast('Recepción confirmada; inventario actualizado por movimiento.','success');await loadReceipts()
    }catch(e){toast(errorText(e),'error')}
  }

  await preload()
  root.querySelectorAll<HTMLButtonElement>('[data-proc-view]').forEach(b=>b.addEventListener('click',()=>{view=b.dataset.procView as ProcurementDesktopView;search='';void refresh()}))
  root.querySelector('[data-refresh]')?.addEventListener('click',()=>void refresh())
  root.querySelector('[data-new-order]')?.addEventListener('click',()=>newOrder())
  await refresh()
}
