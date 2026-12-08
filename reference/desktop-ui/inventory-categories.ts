import type { SupabaseClient } from '@supabase/supabase-js'
import type { OperatorContext } from './context'
import { icon, hydrateIcons } from './design-system/icons'
import { toast } from './ui'
import './inventory.css'

type CategoryRow = {
  category_id:string
  parent_category_id:string|null
  parent_name:string|null
  code:string
  name:string
  description:string|null
  status:string
  sort_order:number
  version_no:number
}

type CategoryDetail = {
  category_id:string
  business_unit_id:string
  parent_category_id:string|null
  code:string
  name:string
  description:string|null
  status:string
  sort_order:number
  version_no:number
  created_at:string
  updated_at:string|null
}

function esc(value:unknown){return String(value??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]!))}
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

async function rpc<T>(client:SupabaseClient,name:string,args:Record<string,unknown>={}){
  const {data,error}=await client.schema('api').rpc(name,args)
  if(error)throw new Error(errorMessage(error))
  return data as T
}

export async function renderInventoryCategories(root:HTMLElement,client:SupabaseClient,context:OperatorContext){
  const cyp=context.businessUnits.find(unit=>unit.code==='CYP')
  if(!cyp)throw new Error('Tu cuenta no tiene acceso autorizado a CYP Comercial.')
  const cypId=cyp.id
  if(!context.permissionCodes.has('INVENTORY.READ'))throw new Error('No tienes permiso INVENTORY.READ.')
  const canManage=context.permissionCodes.has('INVENTORY.MANAGE')
  let rows:CategoryRow[]=[]
  let query=''

  root.innerHTML=`<div class="inventory-shell inventory-screen">
    <div class="cyp-page-heading"><div><div class="cyp-page-heading__title"><span class="cyp-page-heading__slash"></span><h2>Categorías</h2></div><p>Estructura maestra para organizar el catálogo de productos de CYP Comercial.</p></div><div class="inventory-heading-actions"><div class="inventory-context-chip">CYP Comercial</div>${canManage?`<button type="button" class="cyp-button cyp-button--operational" data-category-new>${icon('plus')}<span>Nueva categoría</span></button>`:''}</div></div>
    <div class="inventory-toolbar"><input data-category-search placeholder="Buscar por código o categoría"/><button type="button" class="cyp-button cyp-button--secondary" data-category-refresh><span>Actualizar</span></button></div>
    <div class="inventory-content" data-category-content></div>
  </div>`
  hydrateIcons(root)
  const content=root.querySelector<HTMLElement>('[data-category-content]')!
  const search=root.querySelector<HTMLInputElement>('[data-category-search]')!

  async function load(){
    content.innerHTML='<div class="inventory-loading">Cargando categorías…</div>'
    try{
      rows=(await rpc<CategoryRow[]>(client,'inventory_desktop_category_list',{p_business_unit_id:cypId}))??[]
      const filtered=query?rows.filter(row=>`${row.code} ${row.name} ${row.parent_name??''}`.toLowerCase().includes(query.toLowerCase())):rows
      if(!filtered.length){
        content.innerHTML=`<div class="inventory-empty">${icon('package')}<strong>Sin categorías para este filtro.</strong></div>`
        hydrateIcons(content)
        return
      }
      content.innerHTML=`<div class="cyp-table-wrap"><table class="inventory-table"><thead><tr><th>Código</th><th>Categoría</th><th>Categoría padre</th><th>Orden</th><th>Estado</th>${canManage?'<th></th>':''}</tr></thead><tbody>${filtered.map(row=>`<tr><td>${esc(row.code)}</td><td><strong>${esc(row.name)}</strong>${row.description?`<div class="inventory-cell-note">${esc(row.description)}</div>`:''}</td><td>${esc(row.parent_name??'—')}</td><td>${esc(row.sort_order)}</td><td>${esc(row.status)}</td>${canManage?`<td><button type="button" class="inventory-text-action" data-category-edit="${esc(row.category_id)}">Editar</button></td>`:''}</tr>`).join('')}</tbody></table></div>`
      content.querySelectorAll<HTMLButtonElement>('[data-category-edit]').forEach(button=>button.addEventListener('click',()=>void edit(button.dataset.categoryEdit!)))
    }catch(error){content.innerHTML=`<div class="cyp-alert cyp-alert--critical"><strong>No fue posible cargar Categorías.</strong><div>${esc(errorMessage(error))}</div></div>`}
  }

  function parentOptions(selected:string|null,currentId:string|null){
    return `<option value="">Sin categoría padre</option>`+rows.filter(row=>row.category_id!==currentId&&row.status==='ACTIVE').map(row=>`<option value="${esc(row.category_id)}" ${row.category_id===selected?'selected':''}>${esc(row.name)} (${esc(row.code)})</option>`).join('')
  }

  function closeModal(){document.querySelector('[data-category-modal]')?.remove()}

  function openModal(detail:CategoryDetail|null){
    closeModal()
    const editing=Boolean(detail)
    const modal=document.createElement('div')
    modal.className='inventory-modal-backdrop'
    modal.dataset.categoryModal='true'
    modal.innerHTML=`<section class="inventory-modal" role="dialog" aria-modal="true">
      <div class="inventory-modal__head"><div><p class="eyebrow">CYP COMERCIAL · INVENTARIO</p><h3>${editing?'Editar categoría':'Nueva categoría'}</h3></div><button type="button" class="inventory-modal__close" data-category-close aria-label="Cerrar">×</button></div>
      <form data-category-form>
        <div class="inventory-form-grid">
          <label>Código *<input class="cyp-input" name="code" required maxlength="80" value="${esc(detail?.code??'')}"/></label>
          <label>Nombre *<input class="cyp-input" name="name" required maxlength="180" value="${esc(detail?.name??'')}"/></label>
          <label>Categoría padre<select class="cyp-select" name="parent_category_id">${parentOptions(detail?.parent_category_id??null,detail?.category_id??null)}</select></label>
          <label>Orden<input class="cyp-input" name="sort_order" type="number" min="0" step="1" value="${esc(detail?.sort_order??100)}"/></label>
          ${editing?`<label>Estado<select class="cyp-select" name="status"><option value="ACTIVE" ${detail?.status==='ACTIVE'?'selected':''}>Activa</option><option value="INACTIVE" ${detail?.status==='INACTIVE'?'selected':''}>Inactiva</option></select></label>`:''}
          <label class="inventory-form-full">Descripción<textarea class="cyp-input inventory-textarea" name="description" rows="4">${esc(detail?.description??'')}</textarea></label>
        </div>
        <p class="form-error" data-category-error></p>
        <div class="inventory-modal__actions"><button type="button" class="cyp-button cyp-button--secondary" data-category-close>Cancelar</button><button type="submit" class="cyp-button cyp-button--primary">${editing?'Guardar cambios':'Crear categoría'}</button></div>
      </form>
    </section>`
    document.body.append(modal)
    modal.querySelectorAll<HTMLElement>('[data-category-close]').forEach(node=>node.addEventListener('click',closeModal))
    modal.addEventListener('click',event=>{if(event.target===modal)closeModal()})
    const form=modal.querySelector<HTMLFormElement>('[data-category-form]')!
    form.addEventListener('submit',async event=>{
      event.preventDefault()
      const submit=form.querySelector<HTMLButtonElement>('button[type="submit"]')!
      const errorNode=form.querySelector<HTMLElement>('[data-category-error]')!
      submit.disabled=true
      errorNode.textContent=''
      const data=new FormData(form)
      const common={
        p_code:String(data.get('code')??'').trim(),
        p_name:String(data.get('name')??'').trim(),
        p_description:String(data.get('description')??'').trim()||null,
        p_parent_category_id:String(data.get('parent_category_id')??'')||null,
        p_sort_order:Number(data.get('sort_order')??100),
      }
      try{
        if(detail){
          await rpc(client,'inventory_desktop_category_update',{p_category_id:detail.category_id,p_expected_version_no:detail.version_no,...common,p_status:String(data.get('status')??detail.status)})
          toast('Categoría actualizada.','success')
        }else{
          await rpc(client,'inventory_desktop_category_create',{p_business_unit_id:cypId,...common})
          toast('Categoría creada.','success')
        }
        closeModal()
        await load()
      }catch(error){errorNode.textContent=errorMessage(error)}finally{submit.disabled=false}
    })
  }

  async function edit(categoryId:string){
    try{
      const detail=await rpc<CategoryDetail>(client,'inventory_desktop_category_detail',{p_category_id:categoryId})
      openModal(detail)
    }catch(error){toast(errorMessage(error),'error')}
  }

  root.querySelector('[data-category-new]')?.addEventListener('click',()=>openModal(null))
  root.querySelector('[data-category-refresh]')?.addEventListener('click',()=>void load())
  search.addEventListener('input',()=>{query=search.value.trim();void load()})
  await load()
}
