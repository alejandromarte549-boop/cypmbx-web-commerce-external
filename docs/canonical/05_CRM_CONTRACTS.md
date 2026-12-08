# 14B_CONTRATOS_CRM_WHATSAPP_CHATBOT — ESTADOS_COMANDOS_EVENTOS_IDEMPOTENCIA

> Transcripción de la fuente canónica de diseño. Las referencias a infraestructura privada no constituyen credenciales ni autorización de acceso.

﻿CONTRATOS CRM / WHATSAPP / CHATBOT — ESTADOS, COMANDOS, EVENTOS, IDEMPOTENCIA
FASE 2H — CYPMBX
Fecha: 18 de octubre de 2026
Estado: CANÓNICO PARA IMPLEMENTACIÓN POSTERIOR


1. PRINCIPIOS
• El frontend nunca decide una transición CRM ni ejecuta DML crítico directo.
• CRM gobierna engagement y oportunidad; Communications gobierna conversación/mensaje/bot.
• Todo command valida actor, membership/scope, permission, estado, guards, idempotencia y concurrencia.
• Todo cambio crítico escribe Audit y Events Outbox en la misma transacción cuando corresponda.
• Events son hechos ya confirmados; no sustituyen Commands.


2. OPPORTUNITY STATE MACHINE
Estados baseline por pipeline version:
NEW → NEED_IDENTIFIED → OPTIONS_PRESENTED → PRODUCT_SELECTED → QUOTATION_NEGOTIATION → PURCHASE_INTENT → COORDINATION → READY_FOR_ORDER → WON.
Ramas permitidas según stage_transitions versionadas:
ACTIVE stages → FOLLOW_UP.
ACTIVE/FOLLOW_UP → LOST.
LOST → REACTIVATED → etapa activa autorizada.


Las transiciones exactas viven en `crm.stage_transitions`; no asumir salto libre entre stages.


Guards:
PRODUCT_SELECTED requiere interest/product selected.
QUOTATION_NEGOTIATION requiere quotation/price reference.
FOLLOW_UP requiere Task de próxima acción con owner+due_at.
LOST requiere loss reason; OTHER requiere explicación.
WON requiere Sales reference confirmada.
REACTIVATED conserva closure/history previa.


3. COMMAND: ResolveInboundParty
Owner: Customer/CRM orchestration.
Input mínimo: channel_account_id, external_sender_ref, normalized_contact_point, provider_event_id, attribution metadata opcional.
Proceso:
• valida webhook ya autenticado/deduplicado;
• busca contact point/Party canónica;
• crea Party provisional solo si no existe y policy permite;
• crea/actualiza prospect_profile por business_unit;
• no crea customer_profile comercial todavía.
Output: party_id, prospect_profile_id, resolution_type.
Idempotencia: provider_event_id/contact resolution correlation.


4. COMMAND: CreateOpportunity / ResolveOpportunity
Owner: CRM.
Input: party_id, business_unit_id, source context, optional conversation_id, need context.
Guards: Party válida; membership/business unit; no duplicate command retry.
Regla: no forzar reutilizar una oportunidad cerrada para una necesidad nueva. Puede resolverse una activa solo por reglas explícitas.
Event: crm.opportunity.created.


5. COMMAND: TransitionOpportunityStage
Input: opportunity_id, target_stage_id/code, reason opcional, source HUMAN/BOT/SYSTEM, idempotency_key.
Valida:
• pipeline version de la opportunity;
• transition permitida;
• required permission;
• guards de producto/quote/task/loss/sales link;
• optimistic version/lock para concurrencia.
Efectos atómicos:
• actualiza current_stage;
• inserta stage_history;
• crea closure si WON/LOST cuando corresponde;
• Audit + Outbox.
Errores: CRM_INVALID_TRANSITION, CRM_STAGE_GUARD_FAILED, CRM_LOSS_REASON_REQUIRED, CRM_NEXT_ACTION_REQUIRED.


6. COMMAND: RecordActivity
Owner CRM.
Registra actividad ya ocurrida; no crea automáticamente una Task salvo policy/next_action explícito.
Puede enlazar conversation/message/domain entity.
Append-oriented.


7. COMMAND: CreateNextAction
Owner Tasks mediante CRM orchestration.
Input: opportunity_id, task_type, owner, due_at, description/context.
Regla: CRM no crea una tabla task propia.
Event: tasks.task.created; CRM actualiza SLA projection por consumer.


8. COMMAND: CloseOpportunityLost
Especialización de TransitionOpportunityStage.
Exige loss_reason y explanation cuando catálogo lo requiera.
No elimina Party ni conversaciones ni quotes.
Event: crm.opportunity.lost.


9. COMMAND: ReactivateOpportunity
Solo sobre oportunidad LOST/CLOSED que policy permita.
Crea stage_history y conserva closure previa.
Puede mantener seller affinity o re-ejecutar assignment policy.
Event: crm.opportunity.reactivated.


10. ROUND ROBIN — COMMAND AssignOpportunity
Trigger: opportunity creada, bot_handoff a human, manual authorized re-assignment request u otra policy.
Locking:
• lock opportunity;
• lock/serialize assignment cursor/pool according to implementation;
• snapshot policy_version.
Candidate evaluation:
1) pool membership activo;
2) seller profile activo;
3) People availability compatible;
4) no leave/day off/suspensión;
5) CRM capacity compatible;
6) location/business scope;
7) seller affinity when policy applies.
AssignmentRun conserva TODOS los candidatos evaluados y exclusion codes.
Si no hay elegible: status NO_ELIGIBLE + task/escalation Leader según policy.
Idempotency: opportunity_id + trigger_event + policy_version.
Event: crm.opportunity.assigned.


11. COMMAND ReassignOpportunity
Actor: Leader/Gerencia/permiso autorizado.
Input: opportunity, new seller/pool, reason.
Efectos:
• finaliza assignment vigente;
• crea nueva assignment;
• actualiza projection current seller;
• opcional conversation transfer coordinada;
• Audit crítico.
No se borra asignación anterior.
Event: crm.opportunity.reassigned.


12. SELLER AFFINITY
Consumer de ventas/relación puede actualizar `party_seller_affinities` según policy.
No bloquea override del Leader.
No se interpreta como propiedad absoluta del cliente.


13. SLA AUTOMATION
Worker evalúa opportunity_sla_state + Tasks + policy version.
Casos:
NEW_UNATTENDED
FOLLOWUP_DUE
FOLLOWUP_OVERDUE
NO_NEXT_ACTION
STAGE_STALE
HIGH_PRIORITY_IDLE
QUOTE_NO_FOLLOWUP


Automatización crea Task/reminder/escalation idempotente. No cambia stage por defecto salvo regla aprobada explícita.


14. WHATSAPP INBOUND CONTRACT
Provider → integrations/communications webhook endpoint.
Secuencia:
1) validar firma/token/provider authenticity;
2) calcular provider + external_event_id;
3) insertar webhook_event o detectar duplicado;
4) resolver channel_account;
5) normalizar sender;
6) persistir message con provider_message_id unique;
7) resolver Party/prospect/conversation;
8) persistir attachments/location;
9) emitir communications.message.received;
10) orquestar bot/human según conversation assignment.


Un webhook repetido retorna éxito idempotente cuando ya fue procesado y no repite efectos.


15. WHATSAPP OUTBOUND CONTRACT
Command SendMessage:
Input: conversation_id, sender user/bot context, content/template/attachments, idempotency_key.
Valida conversation scope, assignment, channel account, template/policy/permissions.
Persistir logical message antes/durante provider dispatch según adapter pattern; delivery status se actualiza con provider callbacks.
Retry no crea segundo logical message si idempotency_key coincide.


16. MESSAGE STATES
Logical direction: INBOUND / OUTBOUND / SYSTEM.
Delivery projection según provider: QUEUED/SENT/DELIVERED/READ/FAILED cuando corresponda.
Provider statuses no se mezclan con conversation lifecycle.
Mensaje histórico no se edita para cambiar contenido enviado; correcciones son nuevos mensajes.


17. CONVERSATION ASSIGNMENT
La conversación mantiene owner/queue actual como projection.
Todo cambio genera `conversation_assignments` histórico.
Tipos de owner permitidos conceptualmente: BOT, USER, QUEUE/DOMAIN, LEADER takeover.
No se crea una segunda conversación por transferir de CRM a Credit/MBX; se conserva conversation_id cuando el canal y contexto lo permiten.


18. BOT FLOW STATE MACHINE
Flow identity: bot_flows.
Version lifecycle:
DRAFT → IN_REVIEW → APPROVED → PUBLISHED → RETIRED.
Guards:
• IN_REVIEW requiere graph validation pass.
• APPROVED requiere actor distinto cuando SoD configurada.
• PUBLISHED requiere APPROVED y channel/business scope válido.
• PUBLISHED version es inmutable.
• RETIRED no invalida sesiones históricas.


Commands:
CreateBotFlow
CreateBotFlowVersion
UpsertBotNode/Edge (solo DRAFT)
ValidateBotFlow
SubmitBotFlowForReview
ApproveBotFlowVersion
PublishBotFlowVersion
RetireBotFlowVersion


19. BOT GRAPH VALIDATION
Antes de aprobación/publicación:
• entry node existe;
• todos nodes/edges pertenecen a versión;
• no dangling edges;
• END alcanzable para paths que lo requieren;
• no DOMAIN_ACTION sin definition activa;
• node configs cumplen schemas;
• prohibited action no es publicable;
• loops intencionales deben tener guard/exit/timeout según tipo;
• HUMAN_TRANSFER tiene target strategy válida;
• template refs existen/aprobadas si provider exige.
Error: BOT_FLOW_INVALID_GRAPH.


20. BOT SESSION STATE MACHINE
ACTIVE_BOT → WAITING → ACTIVE_BOT
ACTIVE_BOT → PAUSED_HUMAN
PAUSED_HUMAN → ACTIVE_BOT solo mediante ResumeBot autorizado/guarded
ACTIVE_BOT/WAITING → COMPLETED
ACTIVE_BOT/WAITING → ABANDONED por timeout policy
Any active → ERROR por fallo terminal controlado.


Session conserva flow_version_id exacta.
Cada step añade bot_session_event sequence append-only.


21. COMMAND StartBotSession
Guards:
• conversation elegible;
• published flow resolution;
• no sesión activa incompatible;
• assignment/automation permite BOT.
Idempotencia: conversation + trigger_event + flow_version.


22. COMMAND AdvanceBotSession
Input inbound message/event + session.
Lock session row/version.
Evalúa current node, input, edge conditions, next node.
Writes event/context atomically and dispatches actions via outbox/commands.
No permite dos avances concurrentes del mismo sequence.


23. DOMAIN ACTION CONTRACT
`bot_action_definitions` mapea una acción a owner_domain + command_name + permission/risk level.
`ExecuteBotAction`:
• valida session/node/action;
• crea bot_action_execution STARTED con idempotency key;
• invoca API/Command del dominio propietario;
• guarda result reference sanitizada;
• no escribe tabla externa.


Allowed examples:
INVENTORY.SEARCH_PRODUCTS
INVENTORY.CHECK_AVAILABILITY
BP.GET_AUTHORIZED_PRICES
LOGISTICS.REQUEST_QUOTE
SALES.CREATE_QUOTATION
SALES.GET_ORDER_STATUS
LOGISTICS.GET_DELIVERY_STATUS
CRM.UPDATE_OPPORTUNITY_CONTEXT
CRM.TRANSITION_STAGE
TASKS.CREATE_NEXT_ACTION


Forbidden bot definitions:
BILLING.ISSUE_INVOICE
BILLING.VOID_INVOICE
FINANCE.RECONCILE
FINANCE.POST_JOURNAL_MANUAL
CREDIT.APPROVE
INVENTORY.ADJUST_STOCK
PEOPLE.APPROVE_PAYROLL
IAM.MODIFY_PERMISSION
BP.OUTSIDE_POLICY_PRICE


24. BOT CREATE QUOTATION
Bot puede emitir cotización solo vía Sales Command.
Input se construye desde Party/opportunity/interests + pricing autorizado + delivery quote when applicable.
Sales revalida precio/stock/business guards independientemente del bot.
Idempotency source = bot_action_execution_id.
Event Sales: sales.quotation.issued.
Consumer CRM:
• vincula quotation/opportunity;
• puede transitionar a QUOTATION_NEGOTIATION si transition/guards lo permiten;
• activa Customer Profile comercial por primera quote si aplica.


25. BOT HANDOFF
Command RequestHumanHandoff:
• crea bot_handoff REQUESTED;
• determina target pool/user/domain;
• pausa bot session;
• dispara AssignOpportunity/TransferConversation según contexto;
• mantiene conversation.
AcceptHandoff:
• registra assignment/handoff accepted;
• notifica owner;
• bot no responde mientras PAUSED_HUMAN.


26. ResumeBot
Requiere actor/regla autorizada, flow/session compatible y que conversación no tenga human-exclusive state. Registra assignment/history; nunca borra el período humano.


27. TEMPLATES
Template version lifecycle: DRAFT → IN_REVIEW → APPROVED → ACTIVE/PUBLISHED → RETIRED.
Provider approval puede ser dimensión adicional PENDING/APPROVED/REJECTED.
Rendered content exacto se conserva en message; no se reconstruye histórico con template actual.


28. ATTRIBUTION CONTRACT
Inbound handler crea `attribution_touch` con metadata presente. No inventa campaign/ad IDs.
Una oportunidad puede seleccionar/derivar first-touch/last-touch/primary attribution como projection/reporting, pero todos touches quedan históricos.
Manual correction exige permission + Audit y no destruye touch original; usar supersession/correction record si material.


29. POST-SALE / RECOVERY EVENTS
Input events:
logistics.delivery.completed
sales.sales_order.completed
crm.opportunity.lost


Post-sale policy puede crear Tasks/mensajes según versión.
Recovery case se crea por policy/command; no modifica la opportunity perdida hasta ReactivateOpportunity/new opportunity según workflow elegido.
Recovered sale se enlaza a original opportunity para analytics.


30. EVENTS PRODUCED
crm.prospect.created
crm.opportunity.created
crm.opportunity.assigned
crm.opportunity.reassigned
crm.opportunity.stage_changed
crm.activity.recorded
crm.opportunity.won
crm.opportunity.lost
crm.opportunity.reactivated
crm.future_need.created
crm.recovery.created
crm.recovery.attempted
crm.recovery.closed
communications.message.received
communications.message.sent
communications.message.delivery_updated
communications.conversation.assigned
communications.bot.flow_published
communications.bot.session_started
communications.bot.node_completed
communications.bot.action_executed
communications.bot.handoff_requested
communications.bot.handoff_accepted
communications.bot.session_completed
communications.automation.executed


31. EVENTS CONSUMED
customer.party.created/merged
people.assignment/availability relevant changes
sales.quotation.issued
sales.quotation.accepted
sales.sales_order.confirmed/completed
billing.invoice.issued
billing.payment.verified
logistics.delivery.completed/failed
credit.application.created/decisioned when communication context applies
tasks.task.completed/overdue


32. EVENT ENVELOPE
Usar estándar global:
event_id, event_type, event_version, occurred_at, producer_domain, actor_id, legal_entity/business_unit scope, entity_type/id, correlation_id, causation_id, idempotency_key/source_event, payload sanitizado.


33. IDEMPOTENCY MATRIX
Inbound webhook: provider + external_event_id.
Inbound message: channel_account + provider_message_id.
Opportunity creation from inbound: source_event_id + business_unit/intent resolution.
Assignment: opportunity + trigger_event + policy_version.
Stage transition automation: opportunity + source_event + target_stage.
Bot session start: conversation + trigger + flow_version.
Bot node/action: session + node + deterministic attempt key.
Sales quotation from bot: bot_action_execution_id.
Handoff: session + node/event + target strategy.
Post-sale Task: policy_version + source_event + step_code.
Automation: rule_version + trigger_event_id + action index.


34. RETRY POLICY
Provider/API transient errors: exponential backoff controlled by worker.
Permanent validation/permission error: no blind retry; mark REJECTED/FAILED and surface task/alert when required.
Outbox retries deduplicated by consumer inbox.
Exhausted integrations move to events.dead_letters with safe payload/reference, no secret.


35. CONCURRENCY
Opportunity transition: row version/SELECT FOR UPDATE.
Assignment: lock opportunity + pool cursor/strategy resource.
Conversation assignment: lock current assignment projection.
Bot session advance: lock session/current sequence.
Automation run: unique idempotency key before action.
No optimistic frontend-only enforcement.


36. SECURITY CONTRACT
Browser never sends trusted seller_id/business_unit/permission claims without server resolution.
Scope derived from IAM membership.
Bot technical identity is not Super Admin.
Webhook endpoint authenticates provider before payload effects.
Secrets resolved server-side.
Sensitive provider payload sanitized before Audit/logging.
Messages/attachments accessed only through participant/assignment/domain scope.


37. REALTIME CONTRACT
Private Broadcast only.
Realtime event informs UI; every subsequent write command revalidates auth/permission/current state server-side.
Revocation does not rely solely on an already-open channel.


38. ACCEPTANCE TEST MATRIX
T2H-001 duplicate webhook → one webhook logical effect.
T2H-002 duplicate provider message → one logical message.
T2H-003 new WhatsApp number → Party/prospect/conversation from first message.
T2H-004 existing Party returns → no duplicate Party; prior context available by scope.
T2H-005 same Party creates second opportunity → valid.
T2H-006 invalid pipeline transition → rejected.
T2H-007 PRODUCT_SELECTED without product → rejected.
T2H-008 FOLLOW_UP without due Task → rejected.
T2H-009 LOST without reason → rejected.
T2H-010 Round Robin excludes leave/out-of-shift/suspended/overcapacity.
T2H-011 concurrent assignment → only one active assignment.
T2H-012 returning Party prefers seller affinity when eligible.
T2H-013 Leader reassignment preserves history/reason.
T2H-014 flow DRAFT invalid graph cannot publish.
T2H-015 unapproved flow cannot publish.
T2H-016 old bot session remains on old version after new publication.
T2H-017 human handoff pauses bot.
T2H-018 bot forbidden sensitive action rejected.
T2H-019 bot allowed Sales quotation retry creates one quotation.
T2H-020 first quotation activates customer_profile commercial once.
T2H-021 attachment stored/ref linked correctly.
T2H-022 outbound message retry creates one logical message.
T2H-023 seller cannot read another seller opportunity without scope.
T2H-024 SLA worker re-run does not duplicate task/escalation.
T2H-025 attribution missing provider campaign metadata remains valid, not fabricated.
T2H-026 recovery sale links original opportunity.


39. IMPLEMENTATION ORDER 2H FUTURE MIGRATIONS
1) CRM catalogs/sources/tags/loss reasons.
2) Pipeline definitions/versions/stages/transitions.
3) Prospect/opportunity/history/interests.
4) Assignment pools/policies/runs/affinity.
5) Activities/notes/SLA projection.
6) Attribution/future needs/recovery.
7) Communications attachment/entity/location extensions.
8) Bot flow/version/nodes/edges/publication.
9) Bot sessions/events/actions/handoffs.
10) Templates/automation.
11) Sales source-reference additions.
12) API commands/views.
13) permissions/seeds.
14) RLS/grants/private Broadcast.
15) acceptance/integration tests.


40. CIERRE
Estos contratos son baseline canónico. Cualquier cambio de ownership, customer conversion trigger, pipeline semantics, bot privilege o WhatsApp transport requiere ADR; no se modifica silenciosamente durante implementación.