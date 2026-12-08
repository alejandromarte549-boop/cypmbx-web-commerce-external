# 14_FASE_2H — DISENO_FISICO_CRM_COMMERCIAL_ENGAGEMENT_WHATSAPP_CHATBOT_CYPMBX

> Transcripción de la fuente canónica de diseño. Las referencias a infraestructura privada no constituyen credenciales ni autorización de acceso.

﻿FASE 2H — DISEÑO FÍSICO CRM / COMMERCIAL ENGAGEMENT + WHATSAPP / CHATBOT — CYPMBX
Fecha: 18 de octubre de 2026
Estado: CERRADO DOCUMENTALMENTE / DISEÑO-ONLY


1. OBJETIVO
Cerrar el modelo físico target para CRM, engagement comercial, marketing attribution, WhatsApp y chatbot dentro del CYPMBX Business Ecosystem, reutilizando Foundation, Customer, People, Commercial, Sales, Tasks, Communications, Audit y Events ya definidos. Esta fase no crea infraestructura ni autoriza DDL.


2. FUENTES CANÓNICAS
• 06_DECISIONES_DEL_PROPIETARIO — CUESTIONARIO_210_RESPUESTAS_CERRADAS.
• DOCUMENTO MAESTRO — INTEGRACIÓN CRM, WHATSAPP, FACTURACIÓN Y OPERACIONES CYP COMERCIAL.
• FASE 2A arquitectura física central.
• FASE 2B Foundation, especialmente Customer, Tasks, Communications, Audit y Events.
• FASE 2C Commerce/Sales/Billing.
• FASE 2D People/Workforce.
• FASE 2F Logistics.
• FASE 2G Credit.


3. VEREDICTO ARQUITECTÓNICO
CRM NO será un mega-módulo que duplique clientes, mensajes, productos, inventario, precios, cotizaciones, facturas, pagos, logística o tareas.


Ownership definitivo:
• CUSTOMER: identidad Party/persona/organización y datos maestros de contacto.
• CRM: contexto comercial, oportunidades, pipeline, asignación, actividades, attribution, intención de compra, pérdida, recuperación y postventa comercial.
• COMMUNICATIONS: canales, cuentas WhatsApp/email, conversaciones, mensajes, attachments, webhooks, delivery de mensajes y motor genérico de chatbot.
• PEOPLE: jornada, leave, suspensión y disponibilidad laboral base del vendedor.
• COMMERCIAL: seller_profile y métricas/producción comercial.
• TASKS: próxima acción, SLA operativo materializado, reminders y escalations.
• INVENTORY/BP: catálogo, stock y pricing autorizado.
• SALES: quotations y Sales Orders.
• BILLING/FINANCE: facturación/pagos/dinero.
• LOGISTICS: cálculo/operación de entrega.
• AUDIT/EVENTS: trazabilidad y desacoplamiento global.


4. PARTY, PROSPECTO Y CUSTOMER PROFILE
Regla canónica:
1) el primer inbound WhatsApp debe poder resolver o crear una `customer.party` provisional/identificada;
2) CRM crea/actualiza `crm.prospect_profiles` para el contexto comercial;
3) una Party puede permanecer prospecto sin compra y tener múltiples oportunidades;
4) al emitirse la primera Sales Quotation para esa unidad, se crea/activa el `customer.customer_profile` comercial correspondiente, conforme decisión vigente del propietario;
5) CRM no crea otra tabla maestra de clientes.


El teléfono es identificador operativo importante para resolver inbound, pero NO sustituye la identidad global Party. Se normaliza como `customer.contact_points`; duplicidad/merge siguen las reglas Foundation.


5. PIPELINE VERSIONADO
Tablas target:
• crm.pipeline_definitions
• crm.pipeline_versions
• crm.pipeline_stages
• crm.stage_transitions


Las etapas no estarán hardcodeadas en frontend. Una Pipeline Version publicada queda histórica. Cambiar etapas futuras crea nueva versión; no reescribe oportunidades ya procesadas.


Pipeline baseline confirmado:
01 NEW — Nuevo.
02 NEED_IDENTIFIED — Necesidad identificada.
03 OPTIONS_PRESENTED — Opciones presentadas.
04 PRODUCT_SELECTED — Producto seleccionado.
05 QUOTATION_NEGOTIATION — Cotización/Negociación.
06 PURCHASE_INTENT — Intención de compra.
07 COORDINATION — Coordinación.
08 READY_FOR_ORDER — Listo para orden.
09 WON — Venta cerrada.
10 FOLLOW_UP — Seguimiento.
11 LOST — Perdido.
12 REACTIVATED — Reactivado.


Guards baseline:
• PRODUCT_SELECTED exige al menos un producto/interés activo.
• QUOTATION_NEGOTIATION exige vínculo a cotización o evidencia de precio generado.
• FOLLOW_UP exige owner + próxima acción + fecha.
• LOST exige loss_reason; OTHER exige explicación.
• WON exige vínculo con operación comercial válida, normalmente Sales Order/venta confirmada según contrato Sales.
• REACTIVATED conserva el cierre/pérdida anterior y crea nuevo historial de stage.


6. OPPORTUNITY COMO AGREGADO CRM
`crm.opportunities` representa una necesidad comercial específica, nunca la identidad del cliente.


Campos funcionales principales:
party_id, business_unit_id, pipeline_version_id, current_stage_id, assigned_seller_id, priority_code, purchase_intent_code, purchase_intent_date, budget_amount/currency opcionales, payment_preference, primary_product_id opcional, latest_activity_at, next_action_due_at derivado, outcome, current_assignment_id y timestamps.


Una Party puede tener múltiples oportunidades simultáneas/históricas.


Historial obligatorio:
• opportunity_stage_history append-only.
• opportunity_assignments append-only.
• opportunity_closures append-only.
• activity timeline.


7. PRODUCTOS E INTERESES
CRM puede registrar intereses en `crm.opportunity_interests`, siempre referenciando `inventory.products`/categorías. No copia Product Master.


Eventos diferenciados para analítica:
CONSULTED, PRESENTED, SELECTED, QUOTED, ORDERED, SOLD.


CRM solo consulta disponibilidad/precios permitidos mediante Inventory/BP APIs. No escribe stock ni BP.


8. ROUND ROBIN Y ASIGNACIÓN
Tablas target:
• crm.assignment_pools
• crm.assignment_pool_members
• crm.assignment_policy_versions
• crm.assignment_runs
• crm.assignment_run_candidates
• crm.party_seller_affinities
• crm.opportunity_assignments


Regla:
Round Robin asigna equitativamente entre vendedores elegibles y conserva evidencia de candidatos/evaluación.


Elegibilidad consume:
• commercial.seller_profiles activo;
• People availability projection: dentro de jornada, sin leave/day off/suspensión incompatible;
• CRM workload/capacity policy;
• flags explícitos de disponibilidad comercial;
• business_unit/location/pool adecuados.


CRM NO duplica schedules/leave de People.


Cliente recurrente:
si existe afinidad con vendedor anterior vigente, se prefiere ese vendedor conforme política; Líder puede reasignar con motivo/audit.


Concurrencia:
`AssignOpportunity` usa lock transaccional/advisory por pool u oportunidad y un assignment_run idempotente para impedir doble asignación.


9. CAPACIDAD DEL VENDEDOR
La capacidad es política versionada, no constante de código. Puede considerar oportunidades activas ponderadas, conversaciones activas y carga operativa.


El valor de referencia de 25 oportunidades activas por vendedor permanece PROPUESTA CONFIGURABLE, no decisión funcional confirmada. Debe poder cambiarse sin migration/schema change.


10. ACTIVIDADES Y PRÓXIMA ACCIÓN
CRM posee actividades históricas; Tasks posee trabajo pendiente/agenda operativa.


`crm.activities` registra hechos ya ocurridos: WhatsApp, llamada, cita, quote, seguimiento, visita, negociación, nota, incidencia, venta, postventa, recuperación.


Regla no negociable:
una oportunidad activa que requiera seguimiento no puede quedar en estado equivalente a “contactar después” sin owner y fecha.


`tasks.tasks` es SoR de next action. CRM mantiene solo una proyección `crm.opportunity_sla_state` para bandejas/queries rápidas; no se crea una segunda tarea editable.


11. SLA E INACTIVIDAD
Tablas/policies:
• crm.sla_policy_versions
• crm.opportunity_sla_state
• Tasks/reminders/escalations central.


SLA debe ser configurable por business unit, pipeline/stage, priority y tipo de evento.


Los valores 10/30 minutos para lead nuevo y 24/48 horas para oportunidad activa se mantienen como PROPUESTA inicial, no hardcodeada ni confirmada. Se cargan solo si Super Admin los aprueba como configuración de negocio.


12. TAGS, LOSS REASONS Y NOTAS
Tablas:
• crm.tags
• crm.opportunity_tags
• crm.loss_reasons
• crm.opportunity_closures
• crm.notes


Tags ≠ pipeline stages.
Loss reason es obligatorio para LOST.
Notas pueden tener visibility_scope; notas internas sensibles no se exponen automáticamente a cliente/bot/otros dominios.


13. MARKETING ATTRIBUTION
Tablas:
• crm.sources
• crm.campaigns
• crm.attribution_touches


Cada touch puede guardar: source, platform, campaign, adset/ad cuando exista, advertised_product, external_reference, UTMs/referral metadata, provider_payload sanitizado y occurred_at.


No se exige metadata que el proveedor no entregue. El bot/vendedor puede completar fuente manualmente con auditoría.


Attribution no altera Customer identity. Una Party puede tener múltiples touches y oportunidades.


14. FUTURE NEEDS / POST-SALE / RECOVERY
Tablas:
• crm.future_needs
• crm.recovery_cases
• crm.recovery_attempts
• crm.post_sale_policies


Postventa automática genera Tasks, no otro task engine. Los tiempos 24h/7d/30d del documento CRM quedan como baseline configurable LEGACY/PROPUESTA hasta confirmación específica; no son constantes de código.


Recovery conserva vínculo a opportunity original, seller original, producto/interés, cotización, loss reason, agente de recuperación, intentos y resultado. Una venta recuperada se vincula a la oportunidad/origen para analytics.


15. COMMUNICATIONS COMO TRANSPORTE
Se preservan tablas Foundation existentes:
channels, channel_accounts, conversations, conversation_participants, conversation_assignments, messages, message_deliveries, webhook_events, conversation_links.


2H añade:
• communications.message_attachments
• communications.message_entity_links
• communications.message_locations
• motor de chatbot y templates versionados.


Una conversación es infraestructura compartida por CYP/CRM, MBX, Credit y futuros dominios. CRM agrega semántica mediante `conversation_links` y vínculos de oportunidad; no crea `crm.messages`.


16. WHATSAPP
WhatsApp es canal prioritario V1 y puede existir más de una `channel_account` por business unit/legal scope.


Inbound flow:
Provider webhook → validate signature/authenticity → deduplicate external_event_id → persist webhook event → resolve channel account → normalize sender/contact point → resolve/create Party/prospect → resolve/create conversation → persist message → link opportunity when possible → execute bot/human routing → outbox events.


Provider secrets/tokens:
Secret Manager exclusivamente. Nunca DB plaintext ni frontend.


Webhook y provider retries son idempotentes.


17. MENSAJES Y MULTIMEDIA
`message_attachments` permite imágenes, documentos, voz/audio/video y otros media references mediante Documents/Storage.


`message_locations` guarda ubicación enviada con precisión/label permitidos.


`message_entity_links` enlaza mensajes a quotation, invoice, contract, order, delivery u otra entidad validada; el mensaje no se convierte en SoR de esa entidad.


18. MOTOR GENÉRICO DE CHATBOT
El chatbot vive en `communications`, no en CRM, para reutilización por CYP, MBX, Credit y otros flujos.


Tablas:
• bot_flows
• bot_flow_versions
• bot_flow_nodes
• bot_flow_edges
• bot_flow_publications
• bot_sessions
• bot_session_context
• bot_session_events
• bot_action_definitions
• bot_action_executions
• bot_handoffs


Graph topology es relacional: nodes + edges. `config_json` se permite por node/action para parámetros variables, pero no sustituye FKs/estados/ownership crítico.


19. FLOW VERSIONING / PUBLICACIÓN
State machine:
DRAFT → IN_REVIEW → APPROVED → PUBLISHED → RETIRED.


Publicación exige aprobación explícita.
Una sesión se fija a `flow_version_id` exacto durante toda su ejecución. Editar/publicar otra versión no cambia sesiones históricas.


Una versión PUBLISHED no se edita; se crea nueva versión.


20. NODE TYPES
Baseline:
MESSAGE
OPTIONS
FIELD_CAPTURE
CONDITION
FIELD_ASSIGNMENT
TAG
PRODUCT_QUERY
DOMAIN_ACTION
WEBHOOK
WAIT
HUMAN_TRANSFER
END


Cada node type tiene contrato de input/output y validación antes de publicación.


21. BOT ACTIONS
Toda acción de bot ejecuta Commands/APIs del dominio propietario.


Permitido, sujeto a permisos/guards:
• consultar catálogo/producto;
• consultar disponibilidad de stock;
• solicitar pricing permitido por BP;
• consultar order/delivery status;
• crear/actualizar oportunidad mediante CRM Commands;
• ejecutar transición CRM autorizada;
• crear Sales Quotation mediante Sales Command;
• solicitar cálculo logístico;
• crear Tasks/next action permitida;
• handoff a humano/área.


Prohibido al bot:
• precio fuera de BP;
• aprobar Credit;
• emitir/anular factura;
• verificar/reconciliar dinero;
• crear/alterar GL;
• ajustar inventario;
• aprobar payroll;
• cambiar IAM/permissions;
• ejecutar cualquier acción crítica sin dominio/permiso/guard correspondiente.


22. BOT SESSION / HUMAN HANDOFF
Session states:
ACTIVE_BOT, WAITING, PAUSED_HUMAN, COMPLETED, ABANDONED, ERROR.


Conversation ownership se materializa mediante `conversation_assignments`; no es el mismo estado que bot session.


Handoff:
1) bot crea bot_handoff con reason/target queue/domain/seller preference;
2) conversation assignment cambia mediante Command autorizado;
3) bot session pasa PAUSED_HUMAN;
4) no se envían respuestas automáticas incompatibles;
5) reanudación exige comando/guard explícito o regla de flujo aprobada.


Transferencias entre vendedor, Líder, Credit, soporte o MBX conservan el mismo conversation_id y su historial.


23. TEMPLATES
Tablas:
• communications.message_templates
• message_template_versions
• message_template_approvals


Templates son versionados y scoped por channel/business unit/domain/purpose. Una comunicación histórica conserva template version/rendered content usado.


Provider-specific template IDs/approvals se guardan como referencias, no como identidad canónica de la plantilla.


24. AUTOMATION RULES
Tablas:
• communications.automation_rules
• communications.automation_runs


Automation Rule define trigger, conditions, flow/template/action y versión. Runs son idempotentes y auditables.


Reglas de CRM como follow-up/post-sale pueden crear Tasks o disparar mensajes; no escriben directamente estados de Sales/Finance/Logistics.


25. SALES INTEGRATION
CRM no posee quotation.


Contrato:
CRM Opportunity → `Sales.CreateQuotation(opportunity_id, party_id, context...)` → Sales crea quotation/version → publica `sales.quotation.issued` → CRM actualiza vínculos/proyección y Customer activa customer_profile si era la primera cotización comercial de esa unidad.


Sales debe conservar `crm_opportunity_id`/source reference en quotation/order cuando la operación proviene de CRM.


CRM no modifica quotation lines directamente.


26. CUSTOMER / PEOPLE / COMMERCIAL INTEGRATION
Customer:
Party/contact/address master.


People:
schedule, leave, suspension, availability base.


Commercial:
seller profile, goals/production/incentives.


CRM:
opportunity ownership, assignment workload, activities y relationship context.


27. SECURITY / RLS / API
Schemas `crm` y `communications` permanecen privados.
Browser usa `api` curated endpoints/views/RPC; no DML directo a tablas internas.


Scope baseline:
• Seller: ASSIGNED/OWN.
• Leader: TEAM/business unit según membership.
• Gerencia: business unit/global conforme IAM.
• Audit: read-only controlado.
• Bot/worker: technical service identity + domain authorization.


Internal notes, campaign metadata sensible y provider payloads se filtran por least privilege.


28. REALTIME
Solo Private Broadcast.
Topics sugeridos:
• crm:opportunity:<id>
• crm:user:<user_id>
• communications:conversation:<id>


Realtime transporta cambios UX; no es canal de Commands ni fuente de autorización.


29. IDEMPOTENCIA
Claves críticas:
• webhook: provider + external_event_id unique.
• message: channel_account + provider_message_id unique cuando aplique.
• opportunity inbound creation: normalized trigger key/context para evitar duplicado por retry.
• assignment run: opportunity + assignment trigger/version unique.
• bot action: session + node + attempt/idempotency_key.
• bot quotation action: source_action_execution_id unique en Sales command.
• automation run: rule_version + trigger_entity + trigger_event unique.


Usar events.outbox/inbox/dead_letters definidos en Foundation.


30. EVENTOS CANÓNICOS 2H
Productores CRM:
crm.prospect.created
crm.opportunity.created
crm.opportunity.assigned
crm.opportunity.reassigned
crm.opportunity.stage_changed
crm.activity.recorded
crm.opportunity.lost
crm.opportunity.reactivated
crm.recovery.created
crm.recovery.closed


Productores Communications:
communications.message.received
communications.message.sent
communications.message.failed
communications.conversation.assigned
communications.bot.session_started
communications.bot.node_completed
communications.bot.action_executed
communications.bot.handoff_requested
communications.bot.session_completed


Consumers relevantes:
sales.quotation.issued
sales.sales_order.confirmed
billing.invoice.issued/payment.verified
logistics.delivery.completed
credit.application.created/decisioned
customer.party.merged
people.availability_changed


31. ERRORES ESTABLES
CRM_INVALID_TRANSITION
CRM_STAGE_GUARD_FAILED
CRM_NEXT_ACTION_REQUIRED
CRM_LOSS_REASON_REQUIRED
CRM_ASSIGNMENT_NO_ELIGIBLE_SELLER
CRM_ASSIGNMENT_CONFLICT
CRM_SCOPE_FORBIDDEN
COMMS_DUPLICATE_WEBHOOK
COMMS_DUPLICATE_MESSAGE
COMMS_CONVERSATION_SCOPE_FORBIDDEN
BOT_FLOW_NOT_APPROVED
BOT_FLOW_INVALID_GRAPH
BOT_ACTION_NOT_ALLOWED
BOT_ACTION_DOMAIN_REJECTED
BOT_SESSION_PAUSED_HUMAN
BOT_PROVIDER_ERROR


32. AS-IS → TARGET
• CRM master conceptual → schema crm + Communications integrations.
• contact/client local conceptual → Customer Party global.
• WhatsApp inbox conceptual → Communications central.
• chatbot CYP-only conceptual → generic Communications bot engine.
• tasks/appointments/alerts conceptual → Tasks central + CRM activities/projections.
• Sales/Billing/Inventory/BP/MBX references → APIs/FKs/events; no duplication.
• old conceptual purchase_order customer naming → Sales Order.


33. PENDIENTES EXTERNOS
• Alta y verificación oficial Meta/WhatsApp Business Platform.
• Números/phone_number_ids/WABA reales.
• Provider-specific message/template/window/quality/verification configuration vigente al momento de implementación.
• Exactos SLA/capacity thresholds si Super Admin decide valores distintos del baseline propuesto.


34. PRUEBAS DE ACEPTACIÓN OBLIGATORIAS
• mismo webhook repetido no duplica message/Party/opportunity.
• Party existente se reconoce por contacto normalizado sin crear cliente duplicado.
• inbound nuevo crea prospect context y conversation desde el primer mensaje.
• primera quotation issued activa customer_profile comercial según regla vigente.
• una Party puede abrir varias opportunities.
• transición de stage inválida se rechaza server-side.
• LOST sin reason se rechaza.
• FOLLOW_UP sin next action/fecha se rechaza.
• Round Robin excluye seller no disponible y registra candidatos/razón.
• cliente recurrente prefiere seller anterior cuando política lo indica.
• reasignación Leader conserva historial/motivo.
• bot session histórica permanece ligada a flow version original.
• flow nuevo no publica sin aprobación.
• bot no puede ejecutar acción prohibida.
• handoff pausa bot y conserva conversation completa.
• retry de CreateQuotation bot no duplica quotation.
• attachments/location/entity links conservan trazabilidad.
• Tasks es la única next-action editable; CRM SLA es proyección.
• attribution conserva metadata disponible sin requerir datos inexistentes.
• security impide seller consultar oportunidades ajenas sin scope.


35. DEFINITION OF DONE 2H
Diseño queda cerrado cuando migrations futuras puedan implementarse sin inventar ownership/estado/contratos; Pipeline, Round Robin, Tasks, Communications y Bot tienen límites inequívocos; los rules/config variables no están hardcodeados; todo evento crítico contempla idempotencia/audit; y no existe duplicación de Customer, Product, Sales, Finance o Logistics.


36. NO EJECUTADO
No se creó schema `crm` ni tablas nuevas.
No se conectó Meta.
No se crearon webhooks productivos.
No se crearon secrets.
No se desplegó bot/runtime.
No se alteró Sales/Customer/People/Communications físico actual.
No se provisionó Supabase central.


37. CONCLUSIÓN
FASE 2H cierra el último gran dominio de adquisición/engagement antes del Portal. CRM será el orquestador del contexto comercial; Communications será la plataforma de conversación y bot; Sales/Inventory/BP/Logistics/Credit/Finance seguirán siendo dueños de sus hechos especializados. Esta separación preserva la continuidad del dato desde el primer mensaje sin convertir CRM en un segundo ERP.