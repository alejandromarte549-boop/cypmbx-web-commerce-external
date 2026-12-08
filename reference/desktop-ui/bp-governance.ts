import type { SupabaseClient } from '@supabase/supabase-js'
import type { OperatorContext } from './context'
import { toast } from './ui'
import './bp-governance.css'
import './inventory.css'
import './commerce-recovery.css'

type Mode='recommendations'|'configuration'
type Recommendation={recommendation_id:string;sku:string;product_name:string;recommendation_type:string;current_bp_code:string|null;recommended_bp_code:string|null;confidence_pct:number|null;reason:string;status:string;decision_reason:string|null}
type Envelope={configured:boolean;policy:Record<string,any>}
const esc=(v:unknown)=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]!))
const err=(e:unknown)=>e instanceof Error?e.message:String((e as any)?.message||e||'Error')
const n=(v:unknown)=>v==null?'':String(v)
const metrics=[
  ['ROTATION_RATE','Rotación'],['VELOCITY','Velocidad'],['MARGIN_PCT','Margen'],['PROFIT','Beneficio'],
  ['REVENUE','Ingresos'],['CONVERSION_RATE','Conversión'],['EFFECTIVE_PRICE','Precio efectivo'],
  ['PRICE_LEVEL','Nivel P promedio'],['CAPITAL_IMMOBILIZED','Capital inmovilizado'],['INVENTORY_DAYS','Días de inventario'],
  ['STABILITY','Estabilidad'],['AVAILABILITY','Disponibilidad'],['HISTORY_CYCLES','Ciclos históricos'],
] as const
const fields=['PERFORMANCE_SCORE','CONFIDENCE_PCT','ROTATION_RATE','MARGIN_PCT','INVENTORY_DAYS','AVERAGE_PRICE_LEVEL','UNITS_SOLD','REVENUE','PROFIT','PREDICTION_STATUS','CURRENT_BP_CODE','PREDICTED_BP_CODE','PROBABLE_PRICE_LEVEL']
const types=['MANTENER_BP','CAMBIAR_BP','SUBIR_PRECIO','BAJAR_PRECIO','REVISAR_ESTRATEGIA']
const ops=['EQ','NE','GT','GTE','LT','LTE']

function number(form:FormData,name:string,scale=1){
  const raw=String(form.get(name)??'').trim()
  if(!raw)throw new Error('Completa todos los campos numéricos obligatorios.')
  const value=Number(raw)
  if(!Number.isFinite(value))throw new Error('Existe un valor numérico inválido.')
  return value/scale
}

export async function renderBpGovernance(root:HTMLElement,client:SupabaseClient,context:OperatorContext,businessUnitId:string,mode:Mode){
  async function rpc<T>(name:string,args:Record<string,unknown>={}):Promise<T>{
    const {data,error}=await client.schema('api').rpc(name,args)
    if(error)throw new Error(error.message)
    return data as T
  }

  function closeModal(){document.querySelector('[data-bp-governance-modal]')?.remove()}

  async function decisionModal(row:Recommendation,state:'APPROVED'|'REJECTED'){
    closeModal()
    const modal=document.createElement('div')
    modal.className='inventory-modal-backdrop'
    modal.dataset.bpGovernanceModal='true'
    modal.innerHTML='<section class="inventory-modal" role="dialog" aria-modal="true"><div class="inventory-modal__head"><div><p class="eyebrow">CYP COMERCIAL · BP</p><h3>'+(state==='APPROVED'?'Aprobar recomendación':'Rechazar recomendación')+'</h3></div><button class="inventory-modal__close" type="button" data-close>×</button></div><div class="inventory-action-note"><strong>'+esc(row.sku)+' · '+esc(row.product_name)+'</strong><br/>'+esc(row.recommendation_type)+' · '+esc(row.reason)+'</div><form data-form><label class="inventory-form-full">Motivo *<textarea class="cyp-input inventory-textarea" name="reason" rows="4" maxlength="1000" required></textarea></label><p class="form-error" data-error></p><div class="inventory-modal__actions"><button class="cyp-button cyp-button--secondary" type="button" data-close>Cancelar</button><button class="cyp-button cyp-button--primary" type="submit">'+(state==='APPROVED'?'Aprobar':'Rechazar')+'</button></div></form></section>'
    document.body.append(modal)
    modal.querySelectorAll('[data-close]').forEach(x=>x.addEventListener('click',closeModal))
    modal.addEventListener('click',e=>{if(e.target===modal)closeModal()})
    modal.querySelector<HTMLFormElement>('[data-form]')?.addEventListener('submit',async e=>{
      e.preventDefault()
      const form=e.currentTarget as HTMLFormElement
      const reason=String(new FormData(form).get('reason')??'').trim()
      const error=form.querySelector<HTMLElement>('[data-error]')!
      const button=form.querySelector<HTMLButtonElement>('button[type="submit"]')!
      if(!reason){error.textContent='El motivo es obligatorio.';return}
      button.disabled=true;error.textContent=''
      try{
        await rpc('bp_recommendation_decide',{p_business_unit_id:businessUnitId,p_recommendation_id:row.recommendation_id,p_decision:state,p_reason:reason})
        toast('Decisión BP registrada.','success');closeModal()
        await renderBpGovernance(root,client,context,businessUnitId,'recommendations')
      }catch(e){error.textContent=err(e);button.disabled=false}
    })
  }

  if(mode==='recommendations'){
    if(!context.permissionCodes.has('BP.RECOMMENDATIONS.READ')){root.innerHTML='<div class="recovery-error">Sin permiso para consultar recomendaciones BP.</div>';return}
    root.innerHTML='<div class="recovery-status">Consultando recomendaciones…</div>'
    try{
      const rows=(await rpc<Recommendation[]>('bp_recommendations_list',{p_business_unit_id:businessUnitId,p_status:null,p_limit:500,p_offset:0}))||[]
      if(!rows.length){root.innerHTML='<div class="recovery-empty">No existen recomendaciones BP.</div>';return}
      const canDecide=context.permissionCodes.has('BP.RECOMMENDATIONS.DECIDE')
      root.innerHTML='<div class="recovery-table-wrap"><table class="recovery-table"><thead><tr><th>Producto</th><th>Tipo</th><th>BP actual</th><th>BP sugerido</th><th>Confianza</th><th>Motivo</th><th>Estado</th>'+(canDecide?'<th>Decisión</th>':'')+'</tr></thead><tbody>'+
        rows.map(r=>'<tr><td><strong>'+esc(r.sku)+'</strong><br/>'+esc(r.product_name)+'</td><td>'+esc(r.recommendation_type)+'</td><td>'+esc(r.current_bp_code||'—')+'</td><td>'+esc(r.recommended_bp_code||'—')+'</td><td>'+esc(r.confidence_pct??'—')+'</td><td>'+esc(r.reason)+(r.decision_reason?'<br/><small>'+esc(r.decision_reason)+'</small>':'')+'</td><td>'+esc(r.status)+'</td>'+(canDecide?'<td>'+(r.status==='NEW'?'<div class="bp-decision-actions"><button class="cyp-button cyp-button--secondary" data-decision="APPROVED" data-id="'+esc(r.recommendation_id)+'">Aprobar</button><button class="cyp-button cyp-button--secondary" data-decision="REJECTED" data-id="'+esc(r.recommendation_id)+'">Rechazar</button></div>':'—')+'</td>':'')+'</tr>').join('')+
        '</tbody></table></div>'
      const map=new Map(rows.map(r=>[r.recommendation_id,r]))
      root.querySelectorAll<HTMLButtonElement>('[data-decision]').forEach(b=>b.addEventListener('click',()=>{const row=map.get(b.dataset.id!);if(row)void decisionModal(row,b.dataset.decision as 'APPROVED'|'REJECTED')}))
    }catch(e){root.innerHTML='<div class="recovery-error">'+esc(err(e))+'</div>'}
    return
  }

  const canModel=context.permissionCodes.has('BP.MODEL.CONFIGURE')
  const canRules=context.permissionCodes.has('BP.RECOMMENDATIONS.CONFIGURE')
  if(!canModel&&!canRules){root.innerHTML='<div class="recovery-error">Sin permiso de configuración BP.</div>';return}
  root.innerHTML='<div class="recovery-status">Cargando configuración BP…</div>'

  try{
    const [ie,se,re]=await Promise.all([
      canModel?rpc<Envelope>('bp_intelligence_policy_get',{p_business_unit_id:businessUnitId}):Promise.resolve({configured:false,policy:{}}),
      canModel?rpc<Envelope>('bp_model_score_policy_get',{p_business_unit_id:businessUnitId}):Promise.resolve({configured:false,policy:{}}),
      canRules?rpc<Envelope>('bp_recommendation_rules_get',{p_business_unit_id:businessUnitId}):Promise.resolve({configured:false,policy:{}}),
    ])
    const intel=(ie.policy||{}) as Record<string,any>, cap=(intel.capital||{}) as Record<string,any>, rep=(intel.replenishment||{}) as Record<string,any>, pred=(intel.predictive||{}) as Record<string,any>, pw=(pred.weights||{}) as Record<string,any>
    const scorePolicy=(se.policy||{}) as Record<string,any>
    const recommendationPolicy=(re.policy||{}) as Record<string,any>
    const scoreMap=new Map<string,any>(((scorePolicy.metrics||[]) as Array<any>).map((x:any)=>[String(x.metric),x]))
    let rules:Array<any>=((recommendationPolicy.rules||[]) as Array<any>).map((x:any)=>({...x,conditions:(x.conditions||[]).map((c:any)=>({...c}))}))

    const scoreRows=()=>metrics.map(([code,label])=>{
      const m=scoreMap.get(code)
      return '<tr data-score="'+code+'"><td><label class="inventory-check"><input type="checkbox" data-enabled '+(m?'checked':'')+'/><span>'+label+'</span></label></td><td><input class="cyp-input" type="number" min="0" max="100" step="0.01" data-weight value="'+(m?esc(Number(m.weight)*100):'')+'" /></td><td><select class="cyp-select" data-direction><option value="HIGHER_BETTER" '+(!m||m.direction==='HIGHER_BETTER'?'selected':'')+'>Mayor es mejor</option><option value="LOWER_BETTER" '+(m?.direction==='LOWER_BETTER'?'selected':'')+'>Menor es mejor</option></select></td></tr>'
    }).join('')

    const condition=(c:any,ri:number,ci:number)=>'<div class="bp-condition-row" data-condition="'+ci+'"><select class="cyp-select" data-field>'+fields.map(x=>'<option value="'+x+'" '+(c.field===x?'selected':'')+'>'+x.replace(/_/g,' ')+'</option>').join('')+'</select><select class="cyp-select" data-op>'+ops.map(x=>'<option value="'+x+'" '+(c.op===x?'selected':'')+'>'+x+'</option>').join('')+'</select><input class="cyp-input" data-value value="'+esc(c.value??'')+'" placeholder="Valor"/><button type="button" class="inventory-text-action" data-remove-condition="'+ri+':'+ci+'">Quitar</button></div>'
    const ruleCard=(r:any,i:number)=>'<section class="bp-rule-card" data-rule="'+i+'"><div class="bp-rule-head"><strong>Regla '+(i+1)+'</strong><button class="inventory-text-action" type="button" data-remove-rule="'+i+'">Quitar</button></div><div class="inventory-form-grid"><label>Prioridad<input class="cyp-input" type="number" min="1" data-priority value="'+esc(r.priority??i+1)+'"/></label><label>Recomendación<select class="cyp-select" data-type>'+types.map(x=>'<option value="'+x+'" '+(r.recommendation_type===x?'selected':'')+'>'+x.replace(/_/g,' ')+'</option>').join('')+'</select></label><label>BP específico opcional<input class="cyp-input" data-profile value="'+esc(r.recommended_profile_code??'')+'" placeholder="Ej. BP03"/></label><label class="inventory-check"><input type="checkbox" data-predictive '+(r.recommended_profile_strategy==='PREDICTIVE'?'checked':'')+'/><span>Usar BP predictivo</span></label><label class="inventory-form-full">Motivo<input class="cyp-input" data-reason value="'+esc(r.reason??'')+'" maxlength="500"/></label></div><div class="bp-condition-list" data-condition-list>'+((r.conditions||[]).map((c:any,ci:number)=>condition(c,i,ci)).join(''))+'</div><button class="cyp-button cyp-button--secondary" type="button" data-add-condition="'+i+'">Agregar condición</button></section>'

    root.innerHTML='<div class="bp-config-stack">'+
      (canModel?'<section class="bp-config-card"><div class="bp-config-head"><div><h3>Política de inteligencia</h3><p>Capital, reposición y Predictive Nivel 1. Sin valores automáticos.</p></div><span>'+(ie.configured?'CONFIGURADA':'PENDIENTE')+'</span></div><form data-intel><div class="inventory-form-grid">'+
      '<label>Capital lento · días<input class="cyp-input" type="number" min="1" name="slow" value="'+n(cap.slow_days)+'" required/></label><label>Capital alto · días<input class="cyp-input" type="number" min="1" name="high" value="'+n(cap.high_days)+'" required/></label><label>Capital crítico · días<input class="cyp-input" type="number" min="1" name="critical" value="'+n(cap.critical_days)+'" required/></label>'+
      '<label>Ventana ventas · días<input class="cyp-input" type="number" min="1" name="lookback" value="'+n(rep.lookback_days)+'" required/></label><label>Historial mínimo · unidades<input class="cyp-input" type="number" min="0" step="any" name="history" value="'+n(rep.min_history_units)+'" required/></label><label>Cobertura prioritaria · días<input class="cyp-input" type="number" min="0" step="any" name="priority" value="'+n(rep.priority_coverage_days)+'" required/></label><label>Cobertura normal · días<input class="cyp-input" type="number" min="0" step="any" name="normal" value="'+n(rep.normal_coverage_days)+'" required/></label><label>Cobertura objetivo · días<input class="cyp-input" type="number" min="0" step="any" name="target" value="'+n(rep.target_coverage_days)+'" required/></label><label>Margen mínimo · %<input class="cyp-input" type="number" min="0" max="99.99" step="0.01" name="margin" value="'+(rep.min_margin_pct==null?'':Number(rep.min_margin_pct)*100)+'" required/></label>'+
      '<label>Ciclos mínimos<input class="cyp-input" type="number" min="1" name="cycles" value="'+n(pred.min_cycles)+'" required/></label><label>Ventas mínimas<input class="cyp-input" type="number" min="1" step="any" name="units" value="'+n(pred.min_units_sold)+'" required/></label><label>Confianza mínima · %<input class="cyp-input" type="number" min="0" max="100" step="0.01" name="confidence" value="'+n(pred.min_confidence_pct)+'" required/></label><label>Tolerancia comparables · %<input class="cyp-input" type="number" min="0" step="0.01" name="tolerance" value="'+n(pred.comparable_cost_tolerance_pct)+'" required/></label><label>Descuento comparables · %<input class="cyp-input" type="number" min="0" max="100" step="0.01" name="discount" value="'+n(pred.comparable_discount_pct)+'" required/></label><label>Peso ciclos · %<input class="cyp-input" type="number" min="0" max="100" step="0.01" name="wc" value="'+(pw.cycles==null?'':Number(pw.cycles)*100)+'" required/></label><label>Peso ventas · %<input class="cyp-input" type="number" min="0" max="100" step="0.01" name="ws" value="'+(pw.sales==null?'':Number(pw.sales)*100)+'" required/></label><label>Peso estabilidad · %<input class="cyp-input" type="number" min="0" max="100" step="0.01" name="wst" value="'+(pw.stability==null?'':Number(pw.stability)*100)+'" required/></label>'+
      '</div><p class="form-error" data-intel-error></p><div class="bp-config-actions"><button class="cyp-button cyp-button--primary" type="submit">Guardar política</button></div></form></section>'+
      '<section class="bp-config-card"><div class="bp-config-head"><div><h3>BP Performance Score</h3><p>Selecciona métricas y pesos. La suma debe ser 100%.</p></div><span>'+(se.configured?'CONFIGURADO':'PENDIENTE')+'</span></div><div class="recovery-table-wrap"><table class="recovery-table"><thead><tr><th>Métrica</th><th>Peso %</th><th>Dirección</th></tr></thead><tbody>'+scoreRows()+'</tbody></table></div><p class="form-error" data-score-error></p><div class="bp-config-actions"><button class="cyp-button cyp-button--primary" type="button" data-save-score>Guardar score</button></div></section>':'')+
      (canRules?'<section class="bp-config-card"><div class="bp-config-head"><div><h3>Reglas de recomendaciones</h3><p>La recomendación es consultiva; una aprobación no reasigna automáticamente el BP.</p></div><span>'+(re.configured?'CONFIGURADAS':'PENDIENTE')+'</span></div><div data-rules>'+rules.map(ruleCard).join('')+'</div><div class="bp-config-actions"><button class="cyp-button cyp-button--secondary" type="button" data-add-rule>Agregar regla</button><button class="cyp-button cyp-button--primary" type="button" data-save-rules>Guardar reglas</button></div><p class="form-error" data-rules-error></p></section>':'')+
      '</div>'

    root.querySelector<HTMLFormElement>('[data-intel]')?.addEventListener('submit',async e=>{
      e.preventDefault();const form=e.currentTarget as HTMLFormElement,data=new FormData(form),button=form.querySelector<HTMLButtonElement>('button[type="submit"]')!,error=root.querySelector<HTMLElement>('[data-intel-error]')!
      button.disabled=true;error.textContent=''
      try{
        const policy={capital:{slow_days:number(data,'slow'),high_days:number(data,'high'),critical_days:number(data,'critical')},replenishment:{lookback_days:number(data,'lookback'),min_history_units:number(data,'history'),priority_coverage_days:number(data,'priority'),normal_coverage_days:number(data,'normal'),target_coverage_days:number(data,'target'),min_margin_pct:number(data,'margin',100)},predictive:{min_cycles:number(data,'cycles'),min_units_sold:number(data,'units'),min_confidence_pct:number(data,'confidence'),comparable_cost_tolerance_pct:number(data,'tolerance'),comparable_discount_pct:number(data,'discount'),weights:{cycles:number(data,'wc',100),sales:number(data,'ws',100),stability:number(data,'wst',100)}}}
        await rpc('bp_intelligence_policy_set',{p_business_unit_id:businessUnitId,p_policy:policy});toast('Política guardada.','success');await renderBpGovernance(root,client,context,businessUnitId,'configuration')
      }catch(e){error.textContent=err(e);button.disabled=false}
    })

    root.querySelector<HTMLButtonElement>('[data-save-score]')?.addEventListener('click',async e=>{
      const button=e.currentTarget as HTMLButtonElement,error=root.querySelector<HTMLElement>('[data-score-error]')!;button.disabled=true;error.textContent=''
      try{
        const selected=Array.from(root.querySelectorAll<HTMLElement>('[data-score]')).flatMap(row=>{
          if(!row.querySelector<HTMLInputElement>('[data-enabled]')!.checked)return []
          const weight=Number(row.querySelector<HTMLInputElement>('[data-weight]')!.value)
          return [{metric:row.dataset.score!,weight:weight/100,direction:row.querySelector<HTMLSelectElement>('[data-direction]')!.value}]
        })
        if(!selected.length)throw new Error('Selecciona al menos una métrica.')
        if(Math.abs(selected.reduce((a,x)=>a+x.weight,0)-1)>0.000001)throw new Error('La suma de pesos debe ser 100%.')
        await rpc('bp_model_score_policy_set',{p_business_unit_id:businessUnitId,p_policy:{metrics:selected}});toast('Score guardado.','success');await renderBpGovernance(root,client,context,businessUnitId,'configuration')
      }catch(e){error.textContent=err(e);button.disabled=false}
    })

    function readRules(){
      return Array.from(root.querySelectorAll<HTMLElement>('[data-rule]')).map(rule=>({
        priority:Number(rule.querySelector<HTMLInputElement>('[data-priority]')!.value),
        recommendation_type:rule.querySelector<HTMLSelectElement>('[data-type]')!.value,
        reason:rule.querySelector<HTMLInputElement>('[data-reason]')!.value.trim(),
        recommended_profile_strategy:rule.querySelector<HTMLInputElement>('[data-predictive]')!.checked?'PREDICTIVE':null,
        recommended_profile_code:rule.querySelector<HTMLInputElement>('[data-profile]')!.value.trim()||null,
        conditions:Array.from(rule.querySelectorAll<HTMLElement>('[data-condition]')).map(c=>({field:c.querySelector<HTMLSelectElement>('[data-field]')!.value,op:c.querySelector<HTMLSelectElement>('[data-op]')!.value,value:c.querySelector<HTMLInputElement>('[data-value]')!.value.trim()})),
      }))
    }
    function renderRules(next:Array<any>){rules=next;const holder=root.querySelector<HTMLElement>('[data-rules]');if(holder)holder.innerHTML=rules.map(ruleCard).join('');bindRules()}
    function bindRules(){
      root.querySelector<HTMLButtonElement>('[data-add-rule]')?.addEventListener('click',()=>renderRules([...readRules(),{priority:rules.length+1,recommendation_type:'MANTENER_BP',reason:'',conditions:[{field:'PERFORMANCE_SCORE',op:'GTE',value:''}]}]))
      root.querySelectorAll<HTMLButtonElement>('[data-remove-rule]').forEach(b=>b.addEventListener('click',()=>{const current=readRules();current.splice(Number(b.dataset.removeRule),1);renderRules(current)}))
      root.querySelectorAll<HTMLButtonElement>('[data-add-condition]').forEach(b=>b.addEventListener('click',()=>{const current=readRules(),i=Number(b.dataset.addCondition);current[i].conditions.push({field:'PERFORMANCE_SCORE',op:'GTE',value:''});renderRules(current)}))
      root.querySelectorAll<HTMLButtonElement>('[data-remove-condition]').forEach(b=>b.addEventListener('click',()=>{const current=readRules(),[ri,ci]=b.dataset.removeCondition!.split(':').map(Number);current[ri].conditions.splice(ci,1);renderRules(current)}))
    }
    bindRules()
    root.querySelector<HTMLButtonElement>('[data-save-rules]')?.addEventListener('click',async e=>{
      const button=e.currentTarget as HTMLButtonElement,error=root.querySelector<HTMLElement>('[data-rules-error]')!;button.disabled=true;error.textContent=''
      try{
        const current=readRules()
        if(!current.length)throw new Error('Agrega al menos una regla.')
        if(current.some(r=>!r.reason||!r.conditions.length||r.conditions.some((c:any)=>!c.value)))throw new Error('Cada regla necesita motivo y condiciones completas.')
        await rpc('bp_recommendation_rules_set',{p_business_unit_id:businessUnitId,p_policy:{rules:current}});toast('Reglas guardadas.','success');await renderBpGovernance(root,client,context,businessUnitId,'configuration')
      }catch(e){error.textContent=err(e);button.disabled=false}
    })
  }catch(e){root.innerHTML='<div class="recovery-error">'+esc(err(e))+'</div>'}
}
