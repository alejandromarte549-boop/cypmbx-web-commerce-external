import type { SupabaseClient } from '@supabase/supabase-js'
import type { OperatorContext } from './context'
import { hydrateIcons, icon } from './design-system/icons'
import { toast } from './ui'
import './inventory.css'

type SupplierRow={
  supplier_id:string
  party_id:string
  display_name:string
  party_type:string
  supplier_code:string
  status:string
  payment_terms_days:number
  default_payment_mode:string
  preferred:boolean
  risk_flag:boolean
  notes:string|null
  version_no:number
}
type PartyLookup={party_id:string;display_name:string;party_type:string}
type SupplierDetail=SupplierRow

function esc(v:unknown){return String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]!))}
function errorMessage(error:unknown){
  if(error instanceof Error&&error.message)return error.message
  if(typeof error==='string')return error
  if(error&&typeof error==='object'){
    const r=error as Record<string,unknown>
    const parts=['message','details','hint','code'].map(k=>r[k]).filter((v):v is string=>typeof v==='string'&&v.trim().length>0)
    if(parts.length)return parts.join(' · ')
  }
  return 'No fue posible completar la operación.'
}
function modeLabel(v:string){return ({CASH:'Contado',CREDIT:'Crédito',CONSIGNMENT:'Consignación'} as Record<string,string>)[v]??v}
function statusLabel(v:string){return ({ACTIVE:'Activo',INACTIVE:'Inactivo',BLOCKED:'Bloqueado'} as Record<string,string>)[v]??v}

export async function renderProcurementSuppliers(root:HTMLElement,client:SupabaseClient,context:OperatorContext){
  const cyp=context.businessUnits.find(unit=>unit.code==='CYP')
  if(!cyp)throw new Error('Tu cuenta no tiene acceso autorizado a CYP Comercial.')
  if(!context.permissionCodes.has('PROCUREMENT.READ'))throw new Error('No tienes permiso PROCUREMENT.READ.')
  const canManage=context.permissionCodes.has('PROCUREMENT.MANAGE')
  const buId=cyp.id
  let search=''
  let status=''

  async function rpc<T>(name:string,args:Record<string,unknown>={}){
    const {data,error}=await client.schema('api').rpc(name,args)
    if(error)throw new Error(errorMessage(error))
    return data as T
  }

  root.innerHTML=`<div class="inventory-shell inventory-screen">
    <div class="cyp-page-heading"><div><div class="cyp-page-heading__title"><span class="cyp-page-heading__slash"></span><h2>Proveedores</h2></div><p>Maestro de proveedores de CYP Comercial y condiciones operativas de compra.</p></div><div class="inventory-heading-actions"><div class="inventory-context-chip">CYP Comercial</div>${canManage?`<button type="button" class="cyp-button cyp-button--operational" data-supplier-new>${icon('plus')}<span>Nuevo proveedor</span></button>`:''}</div></div>
    <div class="inventory-toolbar"><input data-supplier-search placeholder="Buscar por código o proveedor"/><select data-supplier-status><option value="">Todos los estados</option><option value="ACTIVE">Activos</option><option value="INACTIVE">Inactivos</option><option value="BLOCKED">Bloqueados</option></select><button type="button" class="cyp-button cyp-button--secondary" data-supplier-refresh><span>Actualizar</span></button></div>
    <div class="inventory-content" data-supplier-content></div>
  </div>`
  hydrateIcons(root)

  const content=root.querySelector<HTMLElement>('[data-supplier-content]')!
  const searchInput=root.querySelector<HTMLInputElement>('[data-supplier-search]')!
  const statusSelect=root.querySelector<HTMLSelectElement>('[data-supplier-status]')!

  async function load(){
    content.innerHTML='<div class="inventory-loading">Cargando proveedores…</div>'
    try{
      const rows=(await rpc<SupplierRow[]>('procurement_desktop_suppliers',{p_business_unit_id:buId,p_search:search||null,p_status:status||null,p_limit:300,p_offset:0}))??[]
      if(!rows.length){content.innerHTML=`<div class="inventory-empty">${icon('truck')}<strong>Sin proveedores para este filtro.</strong></div>`;hydrateIcons(content);return}
      content.innerHTML=`<div class="cyp-table-wrap"><table class="inventory-table"><thead><tr><th>Código</th><th>Proveedor</th><th>Modalidad</th><th>Plazo</th><th>Preferido</th><th>Riesgo</th><th>Estado</th>${canManage?'<th></th>':''}</tr></thead><tbody>${rows.map(r=>`<tr><td>${esc(r.supplier_code)}</td><td><strong>${esc(r.display_name)}</strong><div class="inventory-cell-note">${esc(r.party_type)}</div></td><td>${esc(modeLabel(r.default_payment_mode))}</td><td>${esc(r.payment_terms_days)} días</td><td>${r.preferred?'Sí':'No'}</td><td>${r.risk_flag?'Sí':'No'}</td><td>${esc(statusLabel(r.status))}</td>${canManage?`<td><button type="button" class="inventory-text-action" data-supplier-edit="${esc(r.supplier_id)}">Editar</button></td>`:''}</tr>`).join('')}</tbody></table></div>`
      content.querySelectorAll<HTMLButtonElement>('[data-supplier-edit]').forEach(btn=>btn.addEventListener('click',()=>void edit(btn.dataset.supplierEdit!)))
    }catch(error){content.innerHTML=`<div class="cyp-alert cyp-alert--critical"><strong>No fue posible cargar Proveedores.</strong><div>${esc(errorMessage(error))}</div></div>`}
  }

  function closeModal(){document.querySelector('[data-supplier-modal]')?.remove()}

  function openModal(detail:SupplierDetail|null){
    closeModal()
    const editing=Boolean(detail)
    const modal=document.createElement('div')
    modal.className='inventory-modal-backdrop'
    modal.dataset.supplierModal='true'
    modal.innerHTML=`<section class="inventory-modal" role="dialog" aria-modal="true">
      <div class="inventory-modal__head"><div><p class="eyebrow">CYP COMERCIAL · PROVEEDORES</p><h3>${editing?'Editar proveedor':'Nuevo proveedor'}</h3></div><button type="button" class="inventory-modal__close" data-supplier-close aria-label="Cerrar">×</button></div>
      <form data-supplier-form>
        <div class="inventory-form-grid">
          ${editing?`<label class="inventory-form-full">Party vinculado<input class="cyp-input" value="${esc(detail?.display_name)}" disabled/></label>`:`<label class="inventory-form-full">Buscar Party *<div class="inventory-toolbar"><input class="cyp-input" data-party-query placeholder="Nombre del proveedor"/><button type="button" class="cyp-button cyp-button--secondary" data-party-search>Buscar</button></div><div data-party-results></div><input type="hidden" name="party_id"/></label>`}
          <label>Código *<input class="cyp-input" name="supplier_code" required maxlength="80" value="${esc(detail?.supplier_code??'')}"/></label>
          <label>Modalidad de pago<select class="cyp-select" name="default_payment_mode"><option value="CASH" ${detail?.default_payment_mode==='CASH'||!detail?'selected':''}>Contado</option><option value="CREDIT" ${detail?.default_payment_mode==='CREDIT'?'selected':''}>Crédito</option><option value="CONSIGNMENT" ${detail?.default_payment_mode==='CONSIGNMENT'?'selected':''}>Consignación</option></select></label>
          <label>Días de crédito<input class="cyp-input" name="payment_terms_days" type="number" min="0" step="1" value="${esc(detail?.payment_terms_days??0)}"/></label>
          ${editing?`<label>Estado<select class="cyp-select" name="status"><option value="ACTIVE" ${detail?.status==='ACTIVE'?'selected':''}>Activo</option><option value="INACTIVE" ${detail?.status==='INACTIVE'?'selected':''}>Inactivo</option><option value="BLOCKED" ${detail?.status==='BLOCKED'?'selected':''}>Bloqueado</option></select></label>`:''}
          <label class="inventory-check"><input type="checkbox" name="preferred" ${detail?.preferred?'checked':''}/><span>Proveedor preferido</span></label>
          <label class="inventory-check"><input type="checkbox" name="risk_flag" ${detail?.risk_flag?'checked':''}/><span>Bandera de riesgo</span></label>
          <label class="inventory-form-full">Notas<textarea class="cyp-input inventory-textarea" name="notes" rows="4">${esc(detail?.notes??'')}</textarea></label>
        </div>
        <p class="form-error" data-supplier-error></p>
        <div class="inventory-modal__actions"><button type="button" class="cyp-button cyp-button--secondary" data-supplier-close>Cancelar</button><button type="submit" class="cyp-button cyp-button--primary">${editing?'Guardar cambios':'Crear proveedor'}</button></div>
      </form>
    </section>`
    document.body.append(modal)
    modal.querySelectorAll<HTMLElement>('[data-supplier-close]').forEach(node=>node.addEventListener('click',closeModal))
    modal.addEventListener('click',event=>{if(event.target===modal)closeModal()})

    if(!editing){
      const queryInput=modal.querySelector<HTMLInputElement>('[data-party-query]')!
      const results=modal.querySelector<HTMLElement>('[data-party-results]')!
      const hidden=modal.querySelector<HTMLInputElement>('[name="party_id"]')!
      modal.querySelector('[data-party-search]')?.addEventListener('click',async()=>{
        const q=queryInput.value.trim()
        if(q.length<2){results.innerHTML='<div class="inventory-cell-note">Escribe al menos 2 caracteres.</div>';return}
        results.innerHTML='<div class="inventory-cell-note">Buscando…</div>'
        try{
          const parties=(await rpc<PartyLookup[]>('procurement_desktop_party_lookup',{p_business_unit_id:buId,p_query:q,p_limit:20}))??[]
          results.innerHTML=parties.length?parties.map(p=>`<button type="button" class="inventory-text-action" data-party-id="${esc(p.party_id)}" data-party-name="${esc(p.display_name)}">${esc(p.display_name)} · ${esc(p.party_type)}</button>`).join('<br/>'):'<div class="inventory-cell-note">Sin coincidencias.</div>'
          results.querySelectorAll<HTMLButtonElement>('[data-party-id]').forEach(btn=>btn.addEventListener('click',()=>{
            hidden.value=btn.dataset.partyId??''
            results.innerHTML=`<div class="inventory-action-note"><strong>Seleccionado:</strong> ${esc(btn.dataset.partyName)}</div>`
          }))
        }catch(error){results.innerHTML=`<div class="form-error">${esc(errorMessage(error))}</div>`}
      })
    }

    const form=modal.querySelector<HTMLFormElement>('[data-supplier-form]')!
    form.addEventListener('submit',async event=>{
      event.preventDefault()
      const submit=form.querySelector<HTMLButtonElement>('button[type="submit"]')!
      const errorNode=form.querySelector<HTMLElement>('[data-supplier-error]')!
      const data=new FormData(form)
      const code=String(data.get('supplier_code')??'').trim()
      const terms=Number(data.get('payment_terms_days')??0)
      if(!code){errorNode.textContent='El código es obligatorio.';return}
      if(!Number.isInteger(terms)||terms<0){errorNode.textContent='Los días de crédito deben ser un entero mayor o igual a cero.';return}
      submit.disabled=true
      errorNode.textContent=''
      const common={
        p_supplier_code:code,
        p_payment_terms_days:terms,
        p_default_payment_mode:String(data.get('default_payment_mode')??'CASH'),
        p_preferred:data.get('preferred')==='on',
        p_risk_flag:data.get('risk_flag')==='on',
        p_notes:String(data.get('notes')??'').trim()||null,
      }
      try{
        if(detail){
          await rpc('procurement_desktop_supplier_update',{p_supplier_id:detail.supplier_id,p_expected_version_no:detail.version_no,...common,p_status:String(data.get('status')??detail.status)})
          toast('Proveedor actualizado.','success')
        }else{
          const partyId=String(data.get('party_id')??'')
          if(!partyId){throw new Error('Selecciona el Party que representa al proveedor.')}
          await rpc('procurement_desktop_supplier_create',{p_business_unit_id:buId,p_party_id:partyId,...common})
          toast('Proveedor creado.','success')
        }
        closeModal()
        await load()
      }catch(error){errorNode.textContent=errorMessage(error)}finally{submit.disabled=false}
    })
  }

  async function edit(supplierId:string){
    try{
      const detail=await rpc<SupplierDetail>('procurement_desktop_supplier_detail',{p_supplier_id:supplierId})
      openModal(detail)
    }catch(error){toast(errorMessage(error),'error')}
  }

  root.querySelector('[data-supplier-new]')?.addEventListener('click',()=>openModal(null))
  root.querySelector('[data-supplier-refresh]')?.addEventListener('click',()=>void load())
  let timer=0
  searchInput.addEventListener('input',()=>{search=searchInput.value.trim();window.clearTimeout(timer);timer=window.setTimeout(()=>void load(),250)})
  statusSelect.addEventListener('change',()=>{status=statusSelect.value;void load()})
  await load()
}
