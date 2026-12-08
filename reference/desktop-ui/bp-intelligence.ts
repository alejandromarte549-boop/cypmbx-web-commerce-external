import type { SupabaseClient } from '@supabase/supabase-js'
import type { OperatorContext } from './context'
import { toast } from './ui'
import { renderBpGovernance } from './bp-governance'
import './commerce-recovery.css'
import './inventory.css'

type Tab = 'prices'|'product'|'general'|'purchases'|'suppliers'|'reports'|'recommendations'|'configuration'
type Price = { product_id:string; product_name:string; profile_code:string; price_level:number; final_price:number; authority_required:string; assignment_status:string }
type Product = { product_id:string; sku:string; name:string; status:string }
type PurchaseRow = { product_id:string; sku:string; product_name:string; available_qty:number; units_sold_lookback:number; current_cost:number; last_received_cost:number|null; current_supplier_cost:number|null; viable_cost:number|null; recommended_supplier_id:string|null; supplier_name:string|null; lead_time_days:number|null; recommendation_type:string; recommended_qty:number; reason:string }
type SupplierRow = { supplier_id:string; supplier_name:string; product_id:string; sku:string; product_name:string; historical_cost:number|null; current_cost:number|null; proposed_cost:number|null; cost_variation_pct:number|null; units_purchased:number; units_sold:number; revenue:number; profit:number; rotation_rate:number|null; viable_cost:number|null; risk_level:string|null; recommendation:string|null; period_start:string; period_end:string }
type Report = { report_code:string; generated_at:string; row_count:number; rows:Array<Record<string,unknown>> }

const esc=(v:unknown)=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]!))
const money=(v:unknown)=>new Intl.NumberFormat('es-DO',{style:'currency',currency:'DOP'}).format(Number(v??0))
const num=(v:unknown)=>new Intl.NumberFormat('es-DO',{maximumFractionDigits:2}).format(Number(v??0))
const errorText=(e:unknown)=>{if(e instanceof Error&&e.message)return e.message;if(typeof e==='string')return e;if(e&&typeof e==='object'&&'message'in e)return String((e as {message:unknown}).message);return 'No fue posible completar la operación.'}

export async function renderBpIntelligence(root:HTMLElement,client:SupabaseClient,context:OperatorContext){
  const cyp=context.businessUnits.find(x=>x.code==='CYP')
  if(!cyp)throw new Error('Sin acceso a CYP Comercial.')
  const cypUnit = cyp
  const canPrices=context.permissionCodes.has('BP.PRICES.READ')
  const canResults=context.permissionCodes.has('BP.RESULTS.READ')&&context.permissionCodes.has('BP.COSTS.READ')
  const canProc=context.permissionCodes.has('BP.PROCUREMENT_INTELLIGENCE.READ')&&canResults
  const canRecommendations=context.permissionCodes.has('BP.RECOMMENDATIONS.READ')
  const canConfigure=context.permissionCodes.has('BP.MODEL.CONFIGURE')||context.permissionCodes.has('BP.RECOMMENDATIONS.CONFIGURE')
  if(!canPrices&&!canResults)throw new Error('Sin permisos de BP.')
  let tab:Tab=canPrices?'prices':'general'
  let products:Product[]=[]
  let lastReport:Report|null=null

  async function rpc<T>(name:string,args:Record<string,unknown>={}):Promise<T>{
    const {data,error}=await client.schema('api').rpc(name,args)
    if(error)throw new Error(errorText(error))
    return data as T
  }

  if(canResults){
    products=(await rpc<Product[]>('inventory_desktop_products',{p_business_unit_id:cypUnit.id,p_search:null,p_limit:1000,p_offset:0})||[]).filter(x=>x.status==='ACTIVE')
  }

  const tabs:Array<{key:Tab;label:string;show:boolean}>=[
    {key:'prices',label:'Precios P1–P10',show:canPrices},
    {key:'product',label:'Producto',show:canResults},
    {key:'general',label:'General',show:canResults},
    {key:'purchases',label:'Compras',show:canProc},
    {key:'suppliers',label:'Proveedores',show:canProc},
    {key:'reports',label:'Reportes',show:context.permissionCodes.has('INVENTORY.READ')},
    {key:'recommendations',label:'Recomendaciones',show:canRecommendations},
    {key:'configuration',label:'Configuración BP',show:canConfigure}
  ]
  root.innerHTML='<div class="inventory-shell inventory-screen"><div class="cyp-page-heading"><div><div class="cyp-page-heading__title"><span class="cyp-page-heading__slash"></span><h2>BP · Precios y Análisis</h2></div><p>Pricing, desempeño, compras y proveedores sobre datos canónicos.</p></div><div class="inventory-context-chip">CYP Comercial</div></div>' +
    '<div class="inventory-toolbar">'+tabs.filter(x=>x.show).map(x=>'<button class="cyp-button cyp-button--secondary" data-tab="'+x.key+'">'+x.label+'</button>').join('')+'<span style="flex:1"></span><button class="cyp-button cyp-button--secondary" data-refresh>Actualizar</button></div><div data-content></div></div>'
  const content=root.querySelector<HTMLElement>('[data-content]')!

  function setActive(){root.querySelectorAll<HTMLElement>('[data-tab]').forEach(x=>x.classList.toggle('cyp-button--primary',x.dataset.tab===tab))}
  function table(headers:string[],rows:string[][]){
    if(!rows.length)return '<div class="recovery-empty">Sin datos para este alcance.</div>'
    return '<div class="recovery-table-wrap"><table class="recovery-table"><thead><tr>'+headers.map(h=>'<th>'+esc(h)+'</th>').join('')+'</tr></thead><tbody>'+rows.map(r=>'<tr>'+r.map(c=>'<td>'+c+'</td>').join('')+'</tr>').join('')+'</tbody></table></div>'
  }

  async function prices(){
    const rows=await rpc<Price[]>('bp_product_prices',{p_business_unit_id:cypUnit.id,p_product_id:null,p_limit:1000})
    content.innerHTML='<div class="recovery-status">'+rows.length+' nivel(es) publicados y autorizados para tu usuario.</div>'+table(
      ['Producto','BP','Nivel','Precio','Autoridad','Estado'],
      rows.map(r=>[esc(r.product_name),esc(r.profile_code),'P'+esc(r.price_level),money(r.final_price),esc(r.authority_required),esc(r.assignment_status)])
    )
  }

  async function productDashboard(productId?:string){
    if(!products.length){content.innerHTML='<div class="recovery-empty">No hay productos activos.</div>';return}
    const id=productId||products[0].product_id
    const d=await rpc<Record<string,any>>('bp_product_dashboard',{p_business_unit_id:cypUnit.id,p_product_id:id})
    const pred=(d.predictive||{}) as Record<string,unknown>
    const cycle=(d.latest_cycle||{}) as Record<string,unknown>
    const recommendation=(d.recommendation||{}) as Record<string,unknown>
    content.innerHTML='<div class="inventory-toolbar"><select data-product>'+products.map(p=>'<option value="'+esc(p.product_id)+'" '+(p.product_id===id?'selected':'')+'>'+esc(p.sku)+' · '+esc(p.name)+'</option>').join('')+'</select></div>' +
      '<div class="inventory-kpis">' +
      '<div class="inventory-kpi"><span>Costo</span><strong>'+money(d.current_cost)+'</strong></div>' +
      '<div class="inventory-kpi"><span>BP</span><strong>'+esc(d.bp_code||'—')+'</strong></div>' +
      '<div class="inventory-kpi"><span>Stock disponible</span><strong>'+num(d.stock?.available)+'</strong></div>' +
      '<div class="inventory-kpi"><span>Ventas 30d</span><strong>'+num(d.sales_30?.units)+'</strong></div>' +
      '<div class="inventory-kpi"><span>Beneficio 30d</span><strong>'+money(d.sales_30?.profit)+'</strong></div>' +
      '<div class="inventory-kpi"><span>Score BP</span><strong>'+esc(cycle.performance_score??'—')+'</strong></div>' +
      '<div class="inventory-kpi"><span>Recomendación</span><strong>'+esc(recommendation.type||'—')+'</strong></div>' +
      '<div class="inventory-kpi"><span>Predictivo</span><strong>'+esc(pred.prediction_status||'—')+'</strong></div>' +
      '</div>' +
      '<div class="inventory-action-note"><strong>Recomendación:</strong> '+esc(recommendation.reason||'Sin recomendación pendiente.')+'</div>' +
      '<div class="inventory-action-note"><strong>Predicción:</strong> '+esc(pred.suggested_bp_code||'—')+' · P'+esc(pred.probable_price_level||'—')+' · confianza '+esc(pred.confidence_pct||0)+'%. '+esc(pred.explanation||'')+'</div>' +
      table(['Nivel','Precio','Autoridad'],((d.prices||[]) as Array<Record<string,unknown>>).map(r=>['P'+esc(r.price_level),money(r.final_price),esc(r.authority_required)]))
    content.querySelector<HTMLSelectElement>('[data-product]')?.addEventListener('change',e=>void productDashboard((e.currentTarget as HTMLSelectElement).value))
  }

  async function general(){
    const d=await rpc<Record<string,any>>('bp_general_dashboard',{p_business_unit_id:cypUnit.id})
    const s=d.summary||{}
    const risk=d.risk||{}
    content.innerHTML='<div class="inventory-kpis">' +
      '<div class="inventory-kpi"><span>Productos</span><strong>'+num(s.products)+'</strong></div>' +
      '<div class="inventory-kpi"><span>Stock</span><strong>'+num(s.stock_units)+'</strong></div>' +
      '<div class="inventory-kpi"><span>Ventas 30d</span><strong>'+num(s.sales_units_30)+'</strong></div>' +
      '<div class="inventory-kpi"><span>Ingresos 30d</span><strong>'+money(s.revenue_30)+'</strong></div>' +
      '<div class="inventory-kpi"><span>Beneficio 30d</span><strong>'+money(s.profit_30)+'</strong></div>' +
      '<div class="inventory-kpi"><span>Rotación</span><strong>'+num(s.rotation)+'</strong></div>' +
      '<div class="inventory-kpi"><span>P más usado</span><strong>'+(d.most_used_price_level?'P'+esc(d.most_used_price_level):'—')+'</strong></div>' +
      '<div class="inventory-kpi"><span>Riesgo alto/crítico</span><strong>'+num(risk.high_or_critical)+'</strong></div>' +
      '<div class="inventory-kpi"><span>Capital inmovilizado</span><strong>'+money(risk.immobilized_capital)+'</strong></div>' +
      '<div class="inventory-kpi"><span>Reposición pendiente</span><strong>'+num(d.pending_purchase_recommendations)+'</strong></div>' +
      '<div class="inventory-kpi"><span>Recomendaciones BP</span><strong>'+num(d.pending_bp_recommendations)+'</strong></div></div>' +
      table(['BP','Productos'],((d.products_by_bp||[]) as Array<Record<string,unknown>>).map(r=>[esc(r.profile_code),num(r.product_count)])) +
      table(['BP','Unidades','Ingresos','Beneficio'],((d.sales_by_bp||[]) as Array<Record<string,unknown>>).map(r=>[esc(r.profile_code),num(r.units),money(r.revenue),money(r.profit)]))
  }

  async function purchases(){
    const rows=await rpc<PurchaseRow[]>('bp_purchase_dashboard',{p_business_unit_id:cypUnit.id,p_limit:1000})
    content.innerHTML=table(['Producto','Disponible','Ventas','Costo','Oferta','Costo viable','Proveedor','Lead','Recomendación','Cantidad'],
      rows.map(r=>[esc(r.sku)+' · '+esc(r.product_name),num(r.available_qty),num(r.units_sold_lookback),money(r.current_cost),r.current_supplier_cost==null?'—':money(r.current_supplier_cost),r.viable_cost==null?'—':money(r.viable_cost),esc(r.supplier_name||'—'),r.lead_time_days==null?'—':esc(r.lead_time_days)+' d',esc(r.recommendation_type),num(r.recommended_qty)]))
  }

  async function suppliersView(){
    const rows=await rpc<SupplierRow[]>('bp_supplier_dashboard',{p_business_unit_id:cypUnit.id,p_limit:1000})
    content.innerHTML=table(['Proveedor','Producto','Actual','Oferta','Variación','Comprado','Vendido','Ingresos','Beneficio','Rotación','Riesgo','Recomendación'],
      rows.map(r=>[esc(r.supplier_name),esc(r.sku)+' · '+esc(r.product_name),r.current_cost==null?'—':money(r.current_cost),r.proposed_cost==null?'—':money(r.proposed_cost),r.cost_variation_pct==null?'—':num(Number(r.cost_variation_pct)*100)+'%',num(r.units_purchased),num(r.units_sold),money(r.revenue),money(r.profit),r.rotation_rate==null?'—':num(r.rotation_rate),esc(r.risk_level||'—'),esc(r.recommendation||'—')]))
  }

  function csvValue(v:unknown){const s=String(v??'');return '"'+s.replace(/"/g,'""')+'"'}
  function exportReport(){
    if(!lastReport)return
    const rows=lastReport.rows||[]
    if(!rows.length){toast('No hay filas para exportar.','error');return}
    const headers=Array.from(new Set(rows.flatMap(r=>Object.keys(r))))
    const csv=[headers.map(csvValue).join(','),...rows.map(r=>headers.map(h=>csvValue(r[h])).join(','))].join('\r\n')
    const url=URL.createObjectURL(new Blob([csv],{type:'text/csv;charset=utf-8'}))
    const a=document.createElement('a');a.href=url;a.download='CYP_'+lastReport.report_code+'_'+new Date().toISOString().slice(0,10)+'.csv';a.click();URL.revokeObjectURL(url)
  }

  async function reports(){
    const sensitive=canResults
    const codes=['PRODUCT_CATALOG','STOCK','KARDEX','TRANSFERS','PURCHASES','RECEIPTS','LOTS','LOW_STOCK']
    if(sensitive)codes.push('COSTS','BP_SALES','BP_RESULTS','MONTHLY','DAYS_90','IMMOBILIZED_CAPITAL')
    if(canProc)codes.push('SUPPLIER_NEGOTIATION','PURCHASE_INTELLIGENCE')
    content.innerHTML='<div class="inventory-toolbar"><select data-report>'+codes.map(c=>'<option value="'+c+'">'+c.replace(/_/g,' ')+'</option>').join('')+'</select><button class="cyp-button cyp-button--primary" data-run>Generar</button><button class="cyp-button cyp-button--secondary" data-export disabled>Exportar CSV</button></div><div data-report-content class="recovery-empty">Selecciona un reporte.</div>'
    content.querySelector('[data-run]')?.addEventListener('click',async()=>{
      const code=(content.querySelector<HTMLSelectElement>('[data-report]')!).value
      const target=content.querySelector<HTMLElement>('[data-report-content]')!
      target.textContent='Generando…'
      try{
        lastReport=await rpc<Report>('cyp_legacy_report',{p_business_unit_id:cypUnit.id,p_report_code:code,p_from:null,p_to:null,p_limit:2000})
        const rows=lastReport.rows||[]
        if(!rows.length){target.innerHTML='<div class="recovery-empty">Sin filas.</div>';return}
        const headers=Object.keys(rows[0])
        target.innerHTML=table(headers,rows.map(r=>headers.map(h=>esc(r[h]))))
        const b=content.querySelector<HTMLButtonElement>('[data-export]')!;b.disabled=false
      }catch(e){target.innerHTML='<div class="recovery-error">'+esc(errorText(e))+'</div>'}
    })
    content.querySelector('[data-export]')?.addEventListener('click',exportReport)
  }

  async function refresh(){
    setActive();content.innerHTML='<div class="recovery-status">Consultando datos canónicos…</div>'
    try{
      if(tab==='prices')await prices()
      else if(tab==='product')await productDashboard()
      else if(tab==='general')await general()
      else if(tab==='purchases')await purchases()
      else if(tab==='suppliers')await suppliersView()
      else if(tab==='reports')await reports()
      else if(tab==='recommendations')await renderBpGovernance(content,client,context,cypUnit.id,'recommendations')
      else await renderBpGovernance(content,client,context,cypUnit.id,'configuration')
    }catch(e){content.innerHTML='<div class="recovery-error">'+esc(errorText(e))+'</div>';toast(errorText(e),'error')}
  }

  root.querySelectorAll<HTMLButtonElement>('[data-tab]').forEach(b=>b.addEventListener('click',()=>{tab=b.dataset.tab as Tab;void refresh()}))
  root.querySelector('[data-refresh]')?.addEventListener('click',()=>void refresh())
  await refresh()
}
