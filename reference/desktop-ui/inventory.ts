import type { SupabaseClient } from '@supabase/supabase-js'
import type { OperatorContext } from './context'
import { hydrateIcons, icon } from './design-system/icons'
import { toast } from './ui'
import './inventory.css'

export type InventoryView='stock'|'low-stock'|'products'|'warehouses'|'movements'|'reservations'|'transfers'|'serials'|'counts'

type ProductCategory={category_id:string;code:string;name:string;parent_category_id:string|null;status:string;sort_order:number}
type Uom={uom_id:string;code:string;name:string;symbol:string|null;decimal_allowed:boolean;precision_scale:number;status:string}
type ProductDetail={product_id:string;business_unit_id:string;category_id:string|null;category_name:string|null;uom_id:string;uom_code:string;uom_name:string;sku:string;name:string;description:string|null;product_type:string;serialized:boolean;lot_tracked:boolean;tax_category_code:string|null;critical_stock_qty:number|null;min_stock_qty:number|null;max_stock_qty:number|null;status:string;version_no:number;created_at:string;updated_at:string|null}

const viewMeta:Record<InventoryView,{title:string;description:string;search:boolean;warehouse:boolean}>={
  products:{title:'Productos',description:'Catálogo de productos, SKU, categorías, unidades de medida y reglas de trazabilidad.',search:true,warehouse:false},
  stock:{title:'Existencias / Stock',description:'Disponibilidad física por producto y almacén dentro de CYP Comercial.',search:true,warehouse:true},
  'low-stock':{title:'Existencias bajas',description:'Alertas físicas según niveles configurados por producto.',search:true,warehouse:false},
  warehouses:{title:'Almacenes',description:'Almacenes operativos de CYP Comercial y sus capacidades de venta y recepción.',search:false,warehouse:false},
  movements:{title:'Movimientos / Kardex',description:'Trazabilidad de entradas, salidas y ajustes de inventario.',search:false,warehouse:false},
  reservations:{title:'Reservas',description:'Inventario reservado por procesos comerciales y operativos.',search:false,warehouse:false},
  transfers:{title:'Transferencias',description:'Traslados de mercancía entre almacenes autorizados de CYP Comercial.',search:false,warehouse:false},
  serials:{title:'Series y lotes',description:'Trazabilidad física de seriales, lotes, ubicación y estado.',search:true,warehouse:false},
  counts:{title:'Conteos físicos',description:'Conteos, revisión y publicación de inventario físico.',search:false,warehouse:false},
}

function esc(v:unknown){return String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]!))}
function fmt(v:unknown){if(!v)return '—';const d=new Date(String(v));return Number.isNaN(d.getTime())?String(v):new Intl.DateTimeFormat('es-DO',{dateStyle:'short',timeStyle:'short'}).format(d)}
function num(v:unknown){return new Intl.NumberFormat('es-DO',{maximumFractionDigits:2}).format(Number(v??0))}

function withTimeout<T>(promise:PromiseLike<T>,label:string,ms=12000):Promise<T>{
  return new Promise<T>((resolve,reject)=>{
    const timer=window.setTimeout(()=>reject(new Error(`${label} excedió ${Math.round(ms/1000)} segundos.`)),ms)
    Promise.resolve(promise).then(value=>{window.clearTimeout(timer);resolve(value)},error=>{window.clearTimeout(timer);reject(error)})
  })
}

export async function renderInventoryModule(root:HTMLElement,client:SupabaseClient,context:OperatorContext,view:InventoryView='stock'){
  const cyp=context.businessUnits.find((unit)=>unit.code==='CYP')
  if(!cyp) throw new Error('Tu cuenta no tiene acceso autorizado a CYP Comercial.')
  if(!context.permissionCodes.has('INVENTORY.READ')) throw new Error('No tienes permiso INVENTORY.READ.')

  const canMove=context.permissionCodes.has('INVENTORY.MOVE')
  const canManage=context.permissionCodes.has('INVENTORY.MANAGE')
  const meta=viewMeta[view]
  const buId=cyp.id
  let search=''
  let warehouseId=''
  let categories:ProductCategory[]=[]
  let uoms:Uom[]=[]

  root.innerHTML=`<div class="inventory-shell inventory-screen" data-inventory-view="${view}">
    <div class="cyp-page-heading"><div><div class="cyp-page-heading__title"><span class="cyp-page-heading__slash"></span><h2>${esc(meta.title)}</h2></div><p>${esc(meta.description)}</p></div><div class="inventory-heading-actions"><div class="inventory-context-chip">CYP Comercial</div>${view==='products'&&canManage?`<button type="button" class="cyp-button cyp-button--operational" data-product-new>${icon('plus')}<span>Nuevo producto</span></button>`:''}</div></div>
    ${(meta.search||meta.warehouse)?`<div class="inventory-toolbar">${meta.search?'<input data-search placeholder="Buscar…"/>':''}${meta.warehouse?'<select data-warehouse><option value="">Todos los almacenes</option></select>':''}<button type="button" class="cyp-button cyp-button--secondary" data-refresh><span>Actualizar</span></button></div>`:`<div class="inventory-toolbar inventory-toolbar--compact"><button type="button" class="cyp-button cyp-button--secondary" data-refresh><span>Actualizar</span></button></div>`}
    <div data-content class="inventory-content"></div>
  </div>`
  hydrateIcons(root)

  const content=root.querySelector<HTMLElement>('[data-content]')!
  const searchInput=root.querySelector<HTMLInputElement>('[data-search]')
  const warehouseSelect=root.querySelector<HTMLSelectElement>('[data-warehouse]')

  async function rpc<T=unknown>(name:string,args:Record<string,unknown>={}){
    const result=await withTimeout(Promise.resolve(client.schema('api').rpc(name,args)),`La consulta ${name}`)
    if(result.error)throw result.error
    return result.data as T
  }
  async function loadWarehouses(){
    if(!warehouseSelect)return []
    const rows=(await rpc<any[]>('inventory_desktop_warehouses',{p_business_unit_id:buId}))??[]
    warehouseSelect.innerHTML='<option value="">Todos los almacenes</option>'+rows.map(r=>`<option value="${r.warehouse_id}">${esc(r.name)}</option>`).join('')
    return rows
  }
  async function loadProductCatalogs(){
    if(view!=='products'||!canManage)return
    const [categoryRows,uomRows]=await Promise.all([
      rpc<ProductCategory[]>('inventory_desktop_product_categories',{p_business_unit_id:buId}),
      rpc<Uom[]>('inventory_desktop_uom_catalog'),
    ])
    categories=categoryRows??[]
    uoms=uomRows??[]
  }
  function empty(msg:string){content.innerHTML=`<div class="inventory-empty">${icon('package')}<strong>${esc(msg)}</strong></div>`;hydrateIcons(content)}
  function table(headers:string[],rows:string[][]){if(!rows.length)return empty('Sin registros para este filtro.');content.innerHTML=`<div class="cyp-table-wrap"><table class="inventory-table"><thead><tr>${headers.map(h=>`<th>${esc(h)}</th>`).join('')}</tr></thead><tbody>${rows.map(r=>`<tr>${r.map(c=>`<td>${c}</td>`).join('')}</tr>`).join('')}</tbody></table></div>`}

  function closeProductModal(){document.querySelector('[data-product-modal]')?.remove()}
  function productCategoryOptions(selected:string|null){return `<option value="">Sin categoría</option>`+categories.map(c=>`<option value="${esc(c.category_id)}" ${c.category_id===selected?'selected':''}>${esc(c.name)}</option>`).join('')}
  function productUomOptions(selected:string|null){return uoms.map(u=>`<option value="${esc(u.uom_id)}" ${u.uom_id===selected?'selected':''}>${esc(u.name)} (${esc(u.code)})</option>`).join('')}

  function openProductModal(product:ProductDetail|null){
    if(!uoms.length){toast('No existen unidades de medida activas para crear o editar productos.','error');return}
    closeProductModal()
    const editing=Boolean(product)
    const modal=document.createElement('div')
    modal.className='inventory-modal-backdrop'
    modal.dataset.productModal='true'
    modal.innerHTML=`<section class="inventory-modal" role="dialog" aria-modal="true">
      <div class="inventory-modal__head"><div><p class="eyebrow">CYP COMERCIAL · PRODUCTOS</p><h3>${editing?'Editar producto':'Nuevo producto'}</h3></div><button type="button" class="inventory-modal__close" data-product-close aria-label="Cerrar">×</button></div>
      <form data-product-form>
        <div class="inventory-form-grid">
          <label>SKU *<input class="cyp-input" name="sku" required maxlength="120" value="${esc(product?.sku??'')}" /></label>
          <label>Nombre *<input class="cyp-input" name="name" required maxlength="240" value="${esc(product?.name??'')}" /></label>
          <label>Categoría<select class="cyp-select" name="category_id">${productCategoryOptions(product?.category_id??null)}</select></label>
          <label>Unidad de medida *<select class="cyp-select" name="uom_id" required>${productUomOptions(product?.uom_id??uoms[0]?.uom_id??null)}</select></label>
          <label>Tipo<select class="cyp-select" name="product_type"><option value="STOCK" ${product?.product_type==='STOCK'||!product?'selected':''}>Inventariable</option><option value="NON_STOCK" ${product?.product_type==='NON_STOCK'?'selected':''}>No inventariable</option><option value="SERVICE" ${product?.product_type==='SERVICE'?'selected':''}>Servicio</option></select></label>
          ${editing?`<label>Estado<select class="cyp-select" name="status"><option value="ACTIVE" ${product?.status==='ACTIVE'?'selected':''}>Activo</option><option value="INACTIVE" ${product?.status==='INACTIVE'?'selected':''}>Inactivo</option><option value="ARCHIVED" ${product?.status==='ARCHIVED'?'selected':''}>Archivado</option></select></label>`:''}
          <label>Categoría fiscal<input class="cyp-input" name="tax_category_code" value="${esc(product?.tax_category_code??'')}" /></label>
          <label>Stock crítico<input class="cyp-input" type="number" min="0" step="any" name="critical_stock_qty" value="${esc(product?.critical_stock_qty??'')}" placeholder="Opcional" /></label>
          <label>Stock mínimo<input class="cyp-input" type="number" min="0" step="any" name="min_stock_qty" value="${esc(product?.min_stock_qty??'')}" placeholder="Opcional" /></label>
          <label>Stock máximo<input class="cyp-input" type="number" min="0" step="any" name="max_stock_qty" value="${esc(product?.max_stock_qty??'')}" placeholder="Opcional" /></label>
          <label class="inventory-check"><input type="checkbox" name="serialized" ${product?.serialized?'checked':''}/><span>Control por número de serie</span></label>
          <label class="inventory-check"><input type="checkbox" name="lot_tracked" ${product?.lot_tracked?'checked':''}/><span>Control por lote</span></label>
          <label class="inventory-form-full">Descripción<textarea class="cyp-input inventory-textarea" name="description" rows="4">${esc(product?.description??'')}</textarea></label>
        </div>
        <p class="form-error" data-product-error></p>
        <div class="inventory-modal__actions"><button type="button" class="cyp-button cyp-button--secondary" data-product-close>Cancelar</button><button type="submit" class="cyp-button cyp-button--primary">${editing?'Guardar cambios':'Crear producto'}</button></div>
      </form>
    </section>`
    document.body.append(modal)
    modal.querySelectorAll<HTMLElement>('[data-product-close]').forEach(node=>node.addEventListener('click',closeProductModal))
    modal.addEventListener('click',event=>{if(event.target===modal)closeProductModal()})
    const form=modal.querySelector<HTMLFormElement>('[data-product-form]')!
    const typeNode=form.querySelector<HTMLSelectElement>('[name="product_type"]')!
    const serializedNode=form.querySelector<HTMLInputElement>('[name="serialized"]')!
    const lotNode=form.querySelector<HTMLInputElement>('[name="lot_tracked"]')!
    const syncTracking=()=>{const service=typeNode.value==='SERVICE';if(service){serializedNode.checked=false;lotNode.checked=false}serializedNode.disabled=service;lotNode.disabled=service}
    typeNode.addEventListener('change',syncTracking);syncTracking()
    form.addEventListener('submit',async event=>{
      event.preventDefault()
      const submit=form.querySelector<HTMLButtonElement>('button[type="submit"]')!
      const errorNode=form.querySelector<HTMLElement>('[data-product-error]')!
      submit.disabled=true;errorNode.textContent=''
      const data=new FormData(form)
      try{
        const args={
          p_sku:String(data.get('sku')??'').trim(),p_name:String(data.get('name')??'').trim(),p_description:String(data.get('description')??'').trim()||null,
          p_product_type:String(data.get('product_type')??'STOCK'),p_category_id:String(data.get('category_id')??'')||null,p_uom_id:String(data.get('uom_id')??''),
          p_serialized:data.get('serialized')==='on',p_lot_tracked:data.get('lot_tracked')==='on',p_tax_category_code:String(data.get('tax_category_code')??'').trim()||null,
          p_critical_stock_qty:String(data.get('critical_stock_qty')??'').trim()===''?null:Number(data.get('critical_stock_qty')),
          p_min_stock_qty:String(data.get('min_stock_qty')??'').trim()===''?null:Number(data.get('min_stock_qty')),
          p_max_stock_qty:String(data.get('max_stock_qty')??'').trim()===''?null:Number(data.get('max_stock_qty')),
        }
        if(product){
          await rpc('inventory_desktop_product_update_v2',{p_product_id:product.product_id,p_expected_version_no:product.version_no,...args,p_status:String(data.get('status')??product.status)})
          toast('Producto actualizado.','success')
        }else{
          await rpc('inventory_desktop_product_create_v2',{p_business_unit_id:buId,...args})
          toast('Producto creado.','success')
        }
        closeProductModal();await render()
      }catch(e){errorNode.textContent=e instanceof Error?e.message:String(e)}finally{submit.disabled=false}
    })
  }

  async function editProduct(productId:string){
    try{
      const detail=await rpc<ProductDetail>('inventory_desktop_product_detail',{p_product_id:productId})
      openProductModal(detail)
    }catch(e){toast(e instanceof Error?e.message:String(e),'error')}
  }

  async function renderProducts(){
    const rows=(await rpc<any[]>('inventory_desktop_products',{p_business_unit_id:buId,p_search:search||null,p_limit:300,p_offset:0}))??[]
    if(!rows.length){empty('Sin productos para este filtro.');return}
    content.innerHTML=`<div class="cyp-table-wrap"><table class="inventory-table"><thead><tr><th>SKU</th><th>Producto</th><th>Categoría</th><th>Tipo</th><th>UOM</th><th>Serializado</th><th>Lotes</th><th>Estado</th>${canManage?'<th></th>':''}</tr></thead><tbody>${rows.map(r=>`<tr><td>${esc(r.sku)}</td><td><strong>${esc(r.name)}</strong></td><td>${esc(r.category_name||'—')}</td><td>${esc(r.product_type)}</td><td>${esc(r.uom_code)}</td><td>${r.serialized?'Sí':'No'}</td><td>${r.lot_tracked?'Sí':'No'}</td><td>${esc(r.status)}</td>${canManage?`<td><button type="button" class="inventory-text-action" data-product-edit="${esc(r.product_id)}">Editar</button></td>`:''}</tr>`).join('')}</tbody></table></div>`
    content.querySelectorAll<HTMLButtonElement>('[data-product-edit]').forEach(button=>button.addEventListener('click',()=>{void editProduct(button.dataset.productEdit!)}))
  }

  async function render(){
    content.innerHTML=`<div class="inventory-loading">Cargando ${esc(meta.title.toLowerCase())}…</div>`
    try{
      if(view==='stock'){
        const rows=(await rpc<any[]>('inventory_desktop_stock',{p_business_unit_id:buId,p_warehouse_id:warehouseId||null,p_search:search||null,p_limit:300,p_offset:0}))??[]
        table(['SKU','Producto','Almacén','Disponible','En mano','Reservado','Tránsito','Actualizado'],rows.map(r=>[esc(r.sku),esc(r.product_name),esc(r.warehouse_name),`<strong>${num(r.available_qty)}</strong>`,num(r.on_hand_qty),num(r.reserved_qty),num(r.in_transit_qty),esc(fmt(r.updated_at))]))
      }else if(view==='low-stock'){
        const rows=(await rpc<any[]>('inventory_desktop_low_stock',{p_business_unit_id:buId,p_search:search||null,p_include_normal:false,p_limit:500,p_offset:0}))??[]
        table(['SKU','Producto','Categoría','Disponible','Crítico','Mínimo','Máximo','Estado','Política'],rows.map(r=>[
          esc(r.sku),'<strong>'+esc(r.product_name)+'</strong>',esc(r.category_name||'—'),num(r.available_qty),
          r.critical_stock_qty==null?'—':num(r.critical_stock_qty),r.min_stock_qty==null?'—':num(r.min_stock_qty),
          r.max_stock_qty==null?'—':num(r.max_stock_qty),'<strong>'+esc(r.stock_status)+'</strong>',esc(r.policy_status)
        ]))
      }else if(view==='products'){
        await renderProducts()
      }else if(view==='warehouses'){
        const rows=(await rpc<any[]>('inventory_desktop_warehouses',{p_business_unit_id:buId}))??[]
        table(['Código','Almacén','Tipo','Ventas','Recepciones','Estado'],rows.map(r=>[esc(r.code),`<strong>${esc(r.name)}</strong>`,esc(r.warehouse_type),r.allows_sales?'Sí':'No',r.allows_receipts?'Sí':'No',esc(r.status)]))
      }else if(view==='movements'){
        const rows=(await rpc<any[]>('inventory_desktop_movements',{p_business_unit_id:buId,p_limit:150,p_offset:0}))??[]
        table(['Número','Tipo','Estado','Fecha','Origen','Motivo'],rows.map(r=>[esc(r.movement_number),esc(r.movement_type),esc(r.status),esc(fmt(r.occurred_at)),esc(`${r.source_domain} · ${r.source_entity_type}`),esc(r.reason||'—')]))
      }else if(view==='reservations'){
        const rows=(await rpc<any[]>('inventory_desktop_reservations',{p_business_unit_id:buId,p_limit:150,p_offset:0}))??[]
        table(['Tipo','Estado','Origen','Creada','Expira','Versión'],rows.map(r=>[esc(r.reservation_type),esc(r.status),esc(`${r.source_domain} · ${r.source_entity_type}`),esc(fmt(r.created_at)),esc(fmt(r.expires_at)),esc(r.version_no)]))
      }else if(view==='transfers'){
        const rows=(await rpc<any[]>('inventory_desktop_transfers',{p_business_unit_id:buId,p_limit:150,p_offset:0}))??[]
        content.innerHTML=`${canMove?'<div class="inventory-action-note">Operación autorizada por INVENTORY.MOVE. Las escrituras continúan por comandos canónicos del backend.</div>':''}`
        if(!rows.length){content.insertAdjacentHTML('beforeend','<div class="inventory-empty"><strong>Sin transferencias registradas.</strong></div>');return}
        content.insertAdjacentHTML('beforeend',`<div class="cyp-table-wrap"><table class="inventory-table"><thead><tr><th>Número</th><th>Origen</th><th>Destino</th><th>Estado</th><th>Solicitada</th><th>Versión</th></tr></thead><tbody>${rows.map(r=>`<tr><td>${esc(r.transfer_number)}</td><td>${esc(r.source_warehouse_name)}</td><td>${esc(r.destination_warehouse_name)}</td><td>${esc(r.status)}</td><td>${esc(fmt(r.requested_at))}</td><td>${esc(r.version_no)}</td></tr>`).join('')}</tbody></table></div>`)
      }else if(view==='serials'){
        const rows=(await rpc<any[]>('inventory_desktop_serials',{p_business_unit_id:buId,p_search:search||null,p_limit:200,p_offset:0}))??[]
        table(['Serial','SKU','Producto','Lote','Almacén','Estado'],rows.map(r=>[`<strong>${esc(r.serial_number)}</strong>`,esc(r.sku),esc(r.product_name),esc(r.lot_code||'—'),esc(r.warehouse_name||'—'),esc(r.status)]))
      }else{
        const rows=(await rpc<any[]>('inventory_desktop_counts',{p_business_unit_id:buId,p_limit:150,p_offset:0}))??[]
        content.innerHTML=`${canManage?'<div class="inventory-action-note">Operación autorizada por INVENTORY.MANAGE. Las transiciones usan comandos canónicos del backend.</div>':''}`
        if(!rows.length){content.insertAdjacentHTML('beforeend','<div class="inventory-empty"><strong>Sin conteos físicos registrados.</strong></div>');return}
        content.insertAdjacentHTML('beforeend',`<div class="cyp-table-wrap"><table class="inventory-table"><thead><tr><th>Número</th><th>Almacén</th><th>Estado</th><th>Snapshot</th><th>Inicio</th><th>Publicado</th><th>Versión</th></tr></thead><tbody>${rows.map(r=>`<tr><td>${esc(r.count_number)}</td><td>${esc(r.warehouse_name)}</td><td>${esc(r.status)}</td><td>${esc(fmt(r.snapshot_at))}</td><td>${esc(fmt(r.started_at))}</td><td>${esc(fmt(r.posted_at))}</td><td>${esc(r.version_no)}</td></tr>`).join('')}</tbody></table></div>`)
      }
    }catch(e){const m=e instanceof Error?e.message:String(e);content.innerHTML=`<div class="cyp-alert cyp-alert--critical"><strong>No fue posible cargar ${esc(meta.title)}.</strong><div>${esc(m)}</div></div>`}
  }

  await Promise.all([loadWarehouses(),loadProductCatalogs()])
  await render()
  if(warehouseSelect){warehouseSelect.addEventListener('change',()=>{warehouseId=warehouseSelect.value;void render()})}
  if(searchInput){searchInput.addEventListener('input',()=>{search=searchInput.value.trim();window.clearTimeout((searchInput as any)._t);(searchInput as any)._t=window.setTimeout(()=>void render(),250)})}
  root.querySelector('[data-refresh]')?.addEventListener('click',()=>{void render();toast(`${meta.title} actualizado.`,'success')})
  root.querySelector('[data-product-new]')?.addEventListener('click',()=>openProductModal(null))
}
