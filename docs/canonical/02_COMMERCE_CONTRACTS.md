# 09B_CONTRATOS_COMMERCE — ESTADOS_COMANDOS_EVENTOS_IDEMPOTENCIA

> Transcripción de la fuente canónica de diseño. Las referencias a infraestructura privada no constituyen credenciales ni autorización de acceso.

﻿09B — CONTRATOS COMMERCE CORE
ESTADOS, COMMANDS, EVENTOS E IDEMPOTENCIA
FASE 2C — Versión 1.0 — 18 de octubre de 2026
Estado: DISEÑO CANÓNICO. Los nombres son contratos target; cualquier sustitución requiere ADR o compatibilidad versionada.


1. PRINCIPIOS DE ORQUESTACIÓN
• Commands expresan intención empresarial; no se expone CRUD indiscriminado.
• Cada command valida IAM scope, estado actual, invariantes, idempotencia y optimistic/concurrency version.
• Estado + audit + outbox se persisten en la misma transacción local del dominio.
• Un dominio nunca UPDATEa lifecycle de otro dominio directamente.
• Eventos son hechos pasados; no son órdenes.
• Consumers son idempotentes mediante events.inbox.
• `request_id` y `correlation_id` viajan por toda la cadena.


2. INVENTORY STATE MACHINES


2.1 Reservation
ACTIVE → CONSUMED
ACTIVE → RELEASED
ACTIVE → EXPIRED
ACTIVE → CANCELLED
Estados terminales no regresan a ACTIVE. Una extensión autorizada cambia expires_at/version mientras ACTIVE y genera audit/event.


Commands:
• inventory.create_reservation
• inventory.extend_reservation
• inventory.release_reservation
• inventory.expire_reservation
• inventory.consume_reservation


Guards:
• product físico activo;
• warehouse activo y permitido;
• available stock suficiente bajo lock transaccional;
• no serial duplicado ACTIVE;
• source entity válida;
• TEMPORARY_SALE requiere expires_at.


Eventos:
• inventory.reservation.created.v1
• inventory.reservation.extended.v1
• inventory.reservation.released.v1
• inventory.reservation.expired.v1
• inventory.reservation.consumed.v1


2.2 Stock Movement
Movimiento se crea/postea de manera atómica como POSTED; no existe edición posterior de líneas. Corrección: nuevo REVERSAL.
Commands:
• inventory.post_movement
• inventory.reverse_movement
Eventos:
• inventory.movement.posted.v1
• inventory.movement.reversed.v1
• inventory.stock.changed.v1
Guard central: saldo resultante nunca negativo.


2.3 Transfer Order
DRAFT → REQUESTED → APPROVED → IN_TRANSIT → RECEIVED
DRAFT/REQUESTED/APPROVED → CANCELLED según guardas.
APPROVED→IN_TRANSIT crea TRANSFER_OUT; RECEIVED crea TRANSFER_IN.
Eventos: inventory.transfer.requested/approved/dispatched/received/cancelled.v1.


2.4 Stock Count
DRAFT → IN_PROGRESS → REVIEW → POSTED
DRAFT/IN_PROGRESS/REVIEW → CANCELLED.
POSTED genera únicamente movimientos de ajuste por diferencia; nunca UPDATE directo a stock balance.


3. PROCUREMENT STATE MACHINES


3.1 Purchase Order
DRAFT → SUBMITTED → APPROVED → PARTIALLY_RECEIVED → RECEIVED → CLOSED
DRAFT/SUBMITTED → CANCELLED.
APPROVED puede CANCELLED solo si no existe receipt confirmado y policy lo permite.
RECEIVED se deriva cuando cantidades recibidas válidas cubren líneas; CLOSED es cierre administrativo.


Commands:
• procurement.create_purchase_order
• procurement.submit_purchase_order
• procurement.approve_purchase_order
• procurement.reject_purchase_order
• procurement.cancel_purchase_order
• procurement.close_purchase_order


Approval guards:
• policy vigente por scope/monto/currency;
• aprobador posee permiso requerido;
• SoD cuando policy lo exige;
• totals reproducibles desde líneas;
• supplier y warehouse activos.


Eventos:
• procurement.purchase_order.created.v1
• procurement.purchase_order.submitted.v1
• procurement.purchase_order.approved.v1
• procurement.purchase_order.rejected.v1
• procurement.purchase_order.cancelled.v1
• procurement.purchase_order.closed.v1


3.2 Goods Receipt
DRAFT → CONFIRMED
DRAFT → CANCELLED
CONFIRMED → REVERSED mediante command explícito.
Confirmación crea Inventory RECEIPT_IN en coordinación transaccional/orquestada. Si no puede crear el movimiento, receipt no queda CONFIRMED.


Commands:
• procurement.create_goods_receipt
• procurement.confirm_goods_receipt
• procurement.reverse_goods_receipt
• procurement.cancel_goods_receipt


Eventos:
• procurement.goods_receipt.confirmed.v1
• procurement.goods_receipt.reversed.v1
• procurement.goods_receipt.cancelled.v1
Finance consumirá `confirmed` para reconocer payable según política contable futura; Procurement no lo crea directamente.


3.3 Supplier Warranty
OPEN → PENDING_SUPPLIER → IN_REVIEW → RESOLVED
OPEN/PENDING/IN_REVIEW → REJECTED/CANCELLED según guardas.
Eventos supplier_warranty.opened/status_changed/resolved.v1.


3.4 Sourcing
RUNNING → COMPLETED / FAILED / CANCELLED.
Candidates/allocations/snapshots quedan inmutables al COMPLETED.


4. BP / PRICING STATE MACHINES


4.1 Profile Version
DRAFT → PUBLISHED → RETIRED.
PUBLISHED no editable. Nueva regla = nueva version.


4.2 Product Assignment
NEW → TESTING → EVALUATING → VALIDATED
cualquiera operacional → REQUIRES_ADJUSTMENT
VALIDATED/REQUIRES_ADJUSTMENT → DISCONTINUED.
No se sobrescribe historia de profile_version/cost snapshot.


4.3 Price Authorization
REQUESTED → APPROVED → USED
REQUESTED → REJECTED
REQUESTED/APPROVED → EXPIRED
REQUESTED → CANCELLED
APPROVED → CANCELLED solo antes de USED y con autorización.


Commands:
• bp.request_price_authorization
• bp.approve_price_authorization
• bp.reject_price_authorization
• bp.consume_price_authorization
• bp.expire_price_authorizations


Guards:
• nivel 6–8 exige permiso equivalente a Líder;
• 9–10 Gerencia;
• precio solicitado coincide con nivel BP autorizado;
• operación/ref y assignment coinciden;
• autorización vigente y no utilizada;
• nunca autorización debajo del límite BP.


Eventos:
• bp.price_authorization.requested.v1
• bp.price_authorization.approved.v1
• bp.price_authorization.rejected.v1
• bp.price_authorization.used.v1
• bp.profile_version.published.v1
• bp.product_assignment.changed.v1


5. COMMERCIAL
Production Event no usa state machine editable. POSTED es hecho; reversal genera otro evento/registro relacionado.
Commands:
• commercial.post_production_event
• commercial.reverse_production_event
• commercial.calculate_incentives
• commercial.approve_incentive_calculation
Eventos:
• commercial.production.posted.v1
• commercial.production.reversed.v1
• commercial.incentive.approved.v1
People consumirá incentivo aprobado para payroll en fase 2D.


6. QUOTATION CONTRACT


6.1 Quotation Identity
ACTIVE → CONVERTED
ACTIVE → CANCELLED
CONVERTED permanece consultable.


6.2 Quotation Version
DRAFT → ISSUED
ISSUED → SUPERSEDED cuando se emite una nueva versión.
DRAFT → CANCELLED.
ISSUED es inmutable.


Commands:
• sales.create_quotation
• sales.create_quotation_version
• sales.issue_quotation_version
• sales.cancel_quotation
• sales.requote


Issue guards:
• Party resuelta canónicamente;
• seller autorizado;
• productos/servicios activos;
• BP assignment/profile/price válidos;
• autorización válida si nivel lo exige;
• matemática de líneas/totales reproducible;
• moneda soportada;
• quote no reserva stock.


Eventos:
• sales.quotation.created.v1
• sales.quotation_version.issued.v1
• sales.quotation_version.superseded.v1
• sales.quotation.cancelled.v1


No existe evento “quotation.expired” por paso del tiempo como lifecycle obligatorio. Al intentar convertir, el sistema revalida y puede responder REQUOTE_REQUIRED.


7. SALES ORDER CONTRACT


7.1 Lifecycle canónico
DRAFT → RESERVED → CONFIRMED → FULFILLING → COMPLETED
DRAFT/RESERVED → EXPIRED
DRAFT/RESERVED/CONFIRMED → CANCELLED conforme a consecuencias ya creadas.


IMPORTANTE: no se guardan estados SoR como “PENDING_CASHIER”, “PENDING_CREDIT” o “PENDING_MBX” dentro del Sales Order si esos estados ya pertenecen a Billing/Credit/Logistics. Las bandejas operativas se derivan mediante proyecciones de estados relacionados. Esto evita un segundo lifecycle divergente.


7.2 Create from quotation
Command: `sales.create_order_from_quotation_version`.
Transacción/orquestación:
1. validar quotation_version ISSUED y perteneciente a Party;
2. resolver Party canónica;
3. revalidar BP y vigencia de autorizaciones;
4. comparar precio/reglas actuales; si cambio material → REQUOTE_REQUIRED;
5. revalidar stock;
6. crear order + lines snapshots;
7. solicitar Inventory reservation temporal;
8. si reserva falla, rollback de creación de orden;
9. commit + audit + outbox.


Idempotency scope: `sales:create_order:<business_unit_id>`.
Misma key + mismo hash devuelve misma orden; payload diferente => conflict.


7.3 Mode-specific confirmation guards
CASH: Billing/Caja debe completar el hecho de cobro requerido por política y emitir factura/documento correspondiente antes de liberar fulfillment, salvo regla de pago posterior expresamente configurada.
COD: Billing debe emitir documento requerido y congelar mandato COD; no exige payment VERIFIED antes del despacho.
EXTERNAL_FINANCING: external_financing_request APPROVED.
CP_CREDIT: Credit debe devolver decisión/contrato activable conforme a fase Credit; Sales no decide crédito.
LAYAWAY: layaway_contract ACTIVE y condiciones iniciales cumplidas; tratamiento fiscal exacto depende de policy fiscal aprobada.


El command `sales.confirm_order` evalúa el guard aplicable. No copia el estado externo al order; solo registra que las condiciones de confirmación se cumplieron.


Eventos:
• sales.order.created.v1
• sales.order.reserved.v1
• sales.order.confirmed.v1
• sales.order.expired.v1
• sales.order.cancelled.v1
• sales.order.completed.v1


8. LAYAWAY / APARTADO
DRAFT → ACTIVE → COMPLETED
DRAFT/ACTIVE → CANCELLED según reglas.
ACTIVE → DEFAULTED solo si se aprueba como concepto comercial y sus consecuencias están definidas; no implica delinquency Credit.


Commands:
• sales.create_layaway_contract
• sales.activate_layaway_contract
• sales.record_layaway_schedule
• sales.cancel_layaway_contract
• sales.complete_layaway_contract


Guards:
• Sales Order modalidad LAYAWAY;
• reserva contractual creada;
• términos versionados;
• initial amount/reglas cumplidas;
• cualquier interés productivo requiere policy legal habilitada.


Eventos:
• sales.layaway.activated.v1
• sales.layaway.completed.v1
• sales.layaway.cancelled.v1


9. EXTERNAL FINANCING
DRAFT → SUBMITTED → PENDING → APPROVED/REJECTED
SUBMITTED/PENDING → CANCELLED/ERROR.
Webhook del provider entra por Integrations, deduplicado por external_event_id, y ejecuta command interno idempotente.
Eventos sales.external_financing.submitted/approved/rejected/error.v1.


10. BILLING — INVOICE


Invoice lifecycle materializado:
ISSUED → VOIDED solo mediante workflow/documento permitido.
No se usa UPDATE editable de factura emitida.


Command `billing.issue_invoice` guards:
• Sales Order válido;
• actor con permiso Caja/Billing;
• vendedor no posee permiso por defecto;
• Party y Legal Entity válidas;
• totales recalculados desde order snapshots;
• fiscal authorization/sequence válida cuando aplique;
• no existe invoice activa duplicada para la misma obligación según política;
• idempotency key obligatoria.


Transacción:
invoice + lines + fiscal number allocation + audit + outbox.
NO crea movimiento de Inventory.


Eventos:
• billing.invoice.issued.v1
• billing.invoice.voided.v1
• billing.adjustment.issued.v1


11. BILLING — PAYMENT


Payment states:
RECEIVED → VERIFIED
RECEIVED → REJECTED
VERIFIED → REVERSED mediante reversal record.
REJECTED terminal.


Command `billing.receive_payment`:
• permite uno o múltiples tenders;
• sum(tenders)=amount;
• evidence requerida por método/policy;
• idempotency obligatoria.


Command `billing.verify_payment`:
• actor Caja autorizado;
• existencia real de dinero/comprobante validada;
• payment no rejected/reversed;
• tenders completos;
• aplica uno o varios invoices mediante aplicaciones explícitas;
• no excede balances;
• audit obligatorio.


Finance reconciliation NO modifica VERIFIED a otro estado SoR de Billing. Finance mantiene su reconciliation y Billing/API puede proyectar `reconciled=true` desde integración/evento.


Commands:
• billing.receive_payment
• billing.verify_payment
• billing.reject_payment
• billing.apply_payment
• billing.reverse_payment


Eventos:
• billing.payment.received.v1
• billing.payment.verified.v1
• billing.payment.rejected.v1
• billing.payment.applied.v1
• billing.payment.reversed.v1


Invoice balance/payment status es proyección:
UNPAID: applied_valid=0
PARTIALLY_PAID: 0<applied_valid<invoice payable total
PAID: applied_valid>=payable total
Nunca UPDATE manual de `payment_status`.


12. FULFILLMENT CONTRACT


Estados:
REQUESTED → RESERVED → READY → DISPATCHED → COMPLETED
REQUESTED/RESERVED/READY → CANCELLED.


Command `sales.request_fulfillment` valida Sales Order CONFIRMED o regla específica.
`inventory.consume_reservation_for_fulfillment` + `inventory.post_movement(SALE_OUT)` se ejecutan como consecuencias físicas de dispatch/completion según modalidad operativa definida.


Regla canónica: stock sale-out ocurre cuando el bien sale físicamente del control del almacén, no simplemente cuando Billing emite Invoice.


Para MBX: Fulfillment type MBX crea/solicita Logistics Operation por contrato futuro. Sales mantiene fulfillment; Logistics mantiene transporte/delivery/POD.


Eventos:
• sales.fulfillment.requested.v1
• sales.fulfillment.ready.v1
• sales.fulfillment.dispatched.v1
• sales.fulfillment.completed.v1
• sales.fulfillment.cancelled.v1


13. AFTER-SALES WARRANTY
OPEN → DIAGNOSIS → PENDING_APPROVAL → APPROVED → RESOLVED → CLOSED
Alternativas: PENDING_SUPPLIER; REJECTED; CANCELLED.
Commands:
• after_sales.open_warranty_case
• after_sales.record_diagnosis
• after_sales.approve_warranty_resolution
• after_sales.request_supplier_recovery
• after_sales.resolve_warranty_case
• after_sales.close_case
Eventos correspondientes warranty.opened/approved/resolved/closed.v1.


14. AFTER-SALES RETURN
REQUESTED → UNDER_REVIEW → APPROVED → RECEIVED → COMPLETED
REQUESTED/UNDER_REVIEW → REJECTED/CANCELLED.


Completar return puede orquestar:
• Inventory CUSTOMER_RETURN / QUARANTINE movement;
• Billing adjustment/credit note;
• replacement fulfillment;
• Procurement supplier recovery.
Cada consecuencia tiene su idempotency key derivada del return_case + action_type y se registra con correlation_id común.


Eventos:
• after_sales.return.requested.v1
• after_sales.return.approved.v1
• after_sales.return.received.v1
• after_sales.return.completed.v1
• after_sales.return.rejected.v1


15. END-TO-END FLOWS


15.1 Cash immediate
CRM/Customer → Quotation Version ISSUED → Sales Order + temporary reservation → Caja/Billing Invoice → Payment RECEIVED/VERIFIED según política → Order CONFIRMED → Fulfillment → Inventory SALE_OUT + reservation CONSUMED → Order COMPLETED → Finance recibe payment event posteriormente.


15.2 COD
Quote → Order/reservation → Billing Invoice/document + amount_due COD frozen → Order CONFIRMED → MBX fulfillment/logistics → COD COLLECTED → handover to Caja creates/links Billing payment → VERIFIED según rule → Finance reconciles → fulfillment/order completed conforme delivery.


15.3 External Financing
Quote → Order/reservation → financing request provider → APPROVED → Billing → Order CONFIRMED → fulfillment. REJECTED no altera Credit; Sales ofrece modalidad alternativa.


15.4 CP Credit
Quote → Order/reservation → Credit Application por event/command → Decision/Loan flow futuro → approved/contracted result → Billing/Sales confirmation → fulfillment. Sales nunca calcula score/cuotas/mora.


15.5 Apartado
Quote → Order/reserva contractual → Layaway Contract → initial payment/required billing treatment según policy fiscal → pagos programados → condiciones de entrega cumplidas → fulfillment → Inventory SALE_OUT → contract completed.


15.6 Supplier purchase
Purchase Recommendation/Sourcing → PO → approvals → supplier order → Goods Receipt → Inventory RECEIPT_IN → event a Finance para payable según policy. Pago proveedor ocurre exclusivamente en Finance.


16. IDEMPOTENCY MATRIX
Inventory movement: required, key scoped by movement command/source.
Reservation create/consume/release: required.
PO create/approval: create required; approval unique decision guard.
Goods Receipt confirm/reverse: required.
BP authorization request/consume: required.
Quotation version issue: required when generated by external/retry-prone caller.
Sales Order from quote: always required.
External financing request/webhook: always required.
Invoice issue/adjustment: always required.
Payment receive/verify/apply/reverse: always required.
Fulfillment dispatch/complete: always required.
Return consequences: always required.


17. EVENT ENVELOPE
Todos los eventos usan el envelope global FASE 2A:
event_id, event_type, schema_version, aggregate_type, aggregate_id, occurred_at, actor_id, legal_entity_id/business_unit_id cuando aplique, request_id, correlation_id, idempotency_key, payload versionado.
Payload mínimo; no secretos ni PII innecesaria.


18. ERROR CODES ESTABLES INICIALES
INVENTORY_INSUFFICIENT_AVAILABLE
INVENTORY_SERIAL_ALREADY_RESERVED
INVENTORY_NEGATIVE_STOCK_BLOCKED
RESERVATION_EXPIRED
QUOTE_REQUOTE_REQUIRED
QUOTE_VERSION_NOT_ISSUED
BP_AUTHORIZATION_REQUIRED
BP_AUTHORIZATION_EXPIRED
BP_PRICE_OUTSIDE_POLICY
SALES_ORDER_INVALID_STATE
SALES_ORDER_RESERVATION_FAILED
PROCUREMENT_APPROVAL_REQUIRED
PROCUREMENT_SOD_VIOLATION
GOODS_RECEIPT_INVALID_QUANTITY
BILLING_INVOICE_ALREADY_ISSUED
BILLING_FISCAL_CONFIGURATION_MISSING
PAYMENT_TENDER_TOTAL_MISMATCH
PAYMENT_NOT_VERIFIED
PAYMENT_APPLICATION_EXCEEDS_BALANCE
PAYMENT_ALREADY_REVERSED
FULFILLMENT_EXCEEDS_ORDER_QTY
RETURN_EXCEEDS_NET_SOLD_QTY


19. API COMMAND SURFACE — EJEMPLOS TARGET
POST /v1/sales/quotations
POST /v1/sales/quotations/{id}/versions
POST /v1/sales/quotation-versions/{id}/issue
POST /v1/sales/orders/from-quotation-version/{id}
POST /v1/sales/orders/{id}/confirm
POST /v1/sales/orders/{id}/fulfillments
POST /v1/inventory/reservations
POST /v1/inventory/reservations/{id}/consume
POST /v1/procurement/purchase-orders/{id}/submit
POST /v1/procurement/purchase-orders/{id}/approve
POST /v1/procurement/goods-receipts/{id}/confirm
POST /v1/bp/price-authorizations
POST /v1/billing/invoices
POST /v1/billing/payments
POST /v1/billing/payments/{id}/verify
POST /v1/billing/payments/{id}/reverse
POST /v1/after-sales/returns
POST /v1/after-sales/warranties
Los paths definitivos pueden ajustarse en OpenAPI sin cambiar semantics/ownership.


20. SCHEDULERS / WORKERS 2C
• expire temporary inventory reservations;
• expire BP authorizations;
• expire external financing requests según provider policy;
• expire stale procurement recommendations/sourcing artifacts;
• publish/process outbox;
• retry external webhooks/jobs;
• flag lot expiration/stock risks;
• generate projections/alerts.
Todo job es idempotente y auditable. No job borra transacciones históricas.