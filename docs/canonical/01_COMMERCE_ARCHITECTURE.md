# 09_FASE_2C — DISENO_FISICO_CYP_COMMERCE_CORE_CYPMBX

> Transcripción de la fuente canónica de diseño. Las referencias a infraestructura privada no constituyen credenciales ni autorización de acceso.

﻿FASE 2C — DISEÑO FÍSICO CYP / COMMERCE CORE — CYPMBX
Versión 1.0 — 18 de octubre de 2026
Estado: DISEÑO CANÓNICO CERRADO DOCUMENTALMENTE. NO EJECUTA DDL NI MODIFICA INFRAESTRUCTURA.


1. OBJETIVO
Cerrar el modelo físico de CYP / Commerce Core sobre la arquitectura central definida en FASE 2A y el FOUNDATION definido en FASE 2B. El alcance comprende INVENTORY, PROCUREMENT, BP, COMMERCIAL, SALES, BILLING y AFTER_SALES. Se conserva la lógica de negocio CYP validada y se corrigen duplicidades y fronteras de ownership detectadas durante FASE 1.


2. FUENTES DE VERDAD UTILIZADAS
• Auditoría CYP/SGF de FASE 1.
• Auditoría CRM + Facturación de FASE 1D.
• System of Record definitivo FASE 1E.
• Constitución técnica y decisiones del propietario.
• Diseño físico central FASE 2A.
• FOUNDATION FASE 2B.
• Schema actual CYP en Supabase como fuente AS-IS de constraints, relaciones y lógica reutilizable.
• Apps Script CYP como evidencia funcional/legacy, no como target tecnológico.


3. PRINCIPIO DE CONVERGENCIA
El target no copia el schema CYP actual literalmente. Se reutilizan invariantes correctas y se corrigen ownerships:
• `sales.customers` NO continúa como master. El cliente es `customer.parties` + `customer.customer_profiles`.
• Facturas, fiscalidad y pagos salen de `sales` y pertenecen a `billing`.
• Obligaciones/pagos monetarios de proveedor no pertenecen a Procurement; Finance será el SoR monetario.
• `ORDENES_COMPRA` de cliente queda definitivamente normalizado como Sales Order. Purchase Order solo existe para proveedor.
• Las cotizaciones se versionan con identidad + versiones inmutables.
• Invoice y stock físico quedan desacoplados: Billing documenta el hecho fiscal/económico; Inventory registra el movimiento físico mediante fulfillment confirmado.
• Apartado es producto comercial Sales/Layaway, no préstamo Credit.
• No se habilita un camino activo para precio fuera de BP.


4. DOMINIOS Y OWNERSHIP 2C
INVENTORY: producto, categoría, unidad, almacén, stock, lote, serial, costo, movimientos físicos, reservas, transferencias y conteos.
PROCUREMENT: proveedor como perfil comercial sobre Party, supplier-product, cotizaciones de proveedor, sourcing, Purchase Orders, recepción, incidencias, garantías de proveedor y hechos comerciales de consignación.
BP: perfiles de pricing, versiones, asignaciones de producto, niveles, autorizaciones y análisis/modelado.
COMMERCIAL: vendedor, metas, calendario comercial, eventos de producción e incentivos.
SALES: cotización/versiones, Sales Order, Apartado, solicitudes de financiamiento externo y fulfillment comercial.
BILLING: factura, fiscalidad, cobros, validación de pagos, aplicaciones, reversos y documentos de ajuste.
AFTER_SALES: garantías al cliente, devoluciones y recuperación contra proveedor.


5. INVENTORY — DISEÑO TARGET
Tablas principales:
• inventory.product_categories
• inventory.units_of_measure
• inventory.products
• inventory.warehouses
• inventory.cost_versions
• inventory.lots
• inventory.serials
• inventory.serial_history
• inventory.stock_movements
• inventory.stock_movement_lines
• inventory.stock_balances
• inventory.reservations
• inventory.reservation_lines
• inventory.transfer_orders
• inventory.transfer_order_lines
• inventory.stock_counts
• inventory.stock_count_lines


5.1 Producto
`inventory.products` es el único Product Master del ecosistema para Commerce. Se scopea por business_unit_id. Product types iniciales: STOCK, SERVICE, NON_STOCK. SKU único por business unit. Un SERVICE no participa en stock/reserva/serial.


5.2 Stock
`stock_balances` es una proyección operativa controlada, no un ledger editable. La verdad física histórica está en `stock_movements` + `stock_movement_lines`. Fórmula canónica: available_qty = on_hand_qty - reserved_qty. Ninguna operación puede llevar on_hand o available por debajo de cero.


5.3 Movimientos
Se preservan tipos funcionales actuales: INITIAL, RECEIPT_IN, SALE_OUT, TRANSFER_OUT, TRANSFER_IN, ADJUSTMENT_POSITIVE, ADJUSTMENT_NEGATIVE, CUSTOMER_RETURN, SUPPLIER_RETURN, WRITE_OFF, REVERSAL. Un movimiento POSTED es inmutable. Corrección solo mediante REVERSAL enlazado.


5.4 Reservas
Se normaliza el modelo actual a header + lines. `inventory.reservations` representa el lifecycle y el origen; `reservation_lines` los productos/seriales/cantidades. Tipos iniciales: TEMPORARY_SALE, LAYAWAY, MANUAL_APPROVED. TEMPORARY_SALE requiere expires_at. Baseline inicial configurable: 60 minutos. LAYAWAY usa vigencia contractual, no la ventana corta.


Reglas de reserva:
• Cotización NO reserva stock.
• Sales Order revalida disponibilidad y solicita reserva.
• Reserva ACTIVE reduce available_qty.
• EXPIRED/RELEASED/CANCELLED libera cantidad.
• CONSUMED solo ocurre mediante fulfillment/inventory command confirmado.
• Serial concreto no puede pertenecer simultáneamente a dos reservas ACTIVE.
• Worker procesa expiraciones y genera audit + event.


5.5 Seriales
Serial único por producto/business unit conforme a la regla del producto. Lifecycle mínimo: AVAILABLE, RESERVED, IN_TRANSIT, SOLD, RETURNED, DAMAGED, SCRAPPED. Todo cambio relevante genera serial_history.


5.6 Costos
`cost_versions` permanece porque BP y Procurement necesitan snapshots reproducibles. Versiones de costo son inmutables. Tipos iniciales: ACTUAL, LANDED, STANDARD, REFERENCE.


6. PROCUREMENT — DISEÑO TARGET
Tablas principales:
• procurement.suppliers
• procurement.supplier_products
• procurement.supplier_quotations
• procurement.supplier_quotation_lines
• procurement.supplier_price_tiers
• procurement.purchase_recommendations
• procurement.sourcing_runs
• procurement.sourcing_candidates
• procurement.sourcing_allocations
• procurement.sourcing_recalculation_passes
• procurement.approval_policies
• procurement.purchase_orders
• procurement.purchase_order_lines
• procurement.purchase_order_approvals
• procurement.goods_receipts
• procurement.goods_receipt_lines
• procurement.supplier_incident_types
• procurement.supplier_incidents
• procurement.supplier_warranty_cases
• procurement.supplier_warranty_events
• procurement.supplier_performance_snapshots
• procurement.consignment_contracts
• procurement.consignment_settlement_items


6.1 Supplier + Party
Proveedor no duplica identidad legal. `procurement.suppliers.party_id` referencia `customer.parties`. Procurement almacena supplier_code, términos, estado, scoring operacional y relación comercial; CUSTOMER conserva nombre legal, identificadores y contactos maestros.


6.2 Purchase Orders
Estados base: DRAFT → SUBMITTED → APPROVED → PARTIALLY_RECEIVED → RECEIVED → CLOSED; CANCELLED según guardas. Approval policies son configurables por monto/scope. La aprobación se registra en tabla histórica, no solo en columnas sobrescribibles.


6.3 Goods Receipt
Recepción física y reconocimiento financiero permanecen separados. Confirmar Goods Receipt crea o referencia movimiento INVENTORY RECEIPT_IN. El evento `procurement.goods_receipt.confirmed` puede originar posteriormente un payable en Finance. Procurement no registra el pago monetario.


6.4 Crédito/consignación de proveedor
Las tablas AS-IS `procurement.credit_obligations` y `procurement.credit_payments` NO forman parte del SoR target. Procurement conserva payment_mode/terms y evidencia contractual; Finance crea payable, settlement y treasury transaction.
En consignación, Procurement conserva el contrato y cada `consignment_settlement_item` como hecho comercial derivado de una venta de un serial/unidad bajo consignación. El importe reconocido a pagar se publica a Finance; Procurement no mantiene un ledger monetario paralelo.


6.5 Sourcing y performance
Se preservan las capacidades avanzadas actuales: recomendaciones, runs, candidates, allocations, recálculos, tiers, lead time, availability, incident/warranty metrics y supplier performance snapshots. Los snapshots publicados son inmutables.


7. BP / PRICING — DISEÑO TARGET
Tablas principales:
• bp.profiles
• bp.profile_versions
• bp.product_assignments
• bp.price_levels
• bp.price_authorizations
• bp.model_cycles
• bp.recommendations
• bp.cost_simulations
• bp.sales_tracking
• bp.supplier_analysis


Reglas:
• Profile Version publicada es inmutable.
• Price levels 1–10 se preservan como baseline CYP.
• Niveles 1–5: sin autorización adicional; 6–8: LIDER; 9–10: GERENCIA, conforme al modelo actual, salvo ADR futuro.
• Ningún actor puede aprobar un precio fuera del rango BP vigente.
• `price_authorizations` es idempotente, acotada a operación y consumible una sola vez.
• `bp.price_exceptions` AS-IS queda clasificada LEGACY; no se crea como camino operativo nuevo porque representa excepciones por debajo del límite BP y contradice la decisión global.
• Rounding vive en profile_version y es versionado; el comportamiento CEILING existente se conserva como seed inicial, no como restricción irreversible del motor.


8. COMMERCIAL — DISEÑO TARGET
Tablas principales:
• commercial.seller_profiles
• commercial.goals
• commercial.commercial_calendar
• commercial.production_events
• commercial.incentive_rules
• commercial.incentive_calculations


Seller Profile referencia People employee + IAM user + business unit. No duplica empleado ni usuario.
Production Events son append-only; correcciones por reversal. Incentive Rule publicada es versionada/inmutable. Commercial calcula incentivo; People lo incorpora a payroll; Finance desembolsa.


9. SALES — DISEÑO TARGET
Tablas principales:
• sales.quotations
• sales.quotation_versions
• sales.quotation_version_lines
• sales.sales_orders
• sales.sales_order_lines
• sales.layaway_contracts
• sales.layaway_schedule
• sales.external_financing_requests
• sales.fulfillments
• sales.fulfillment_lines


9.1 Cotización
`sales.quotations` es identidad/lifecycle. `quotation_versions` contiene cada versión. `quotation_version_lines` guarda snapshots inmutables de producto/servicio, descripción, almacén sugerido, costo, BP profile/version/level/auth, precio, impuesto, subtotal y total.
Una cotización puede reabrirse y generar una nueva versión. Las versiones anteriores nunca se reescriben. No existe expiración automática obligatoria de la identidad; al convertir a orden se revalidan precio, BP, stock y condiciones vigentes y, si cambiaron materialmente, se exige nueva versión.


9.2 Sales Order
Sales Order nace de una quotation_version aceptada o de un flujo explícitamente permitido. Al crear desde quote:
1. valida Party/customer profile;
2. valida seller scope;
3. revalida BP/autorización;
4. revalida stock;
5. crea Sales Order + líneas snapshot;
6. solicita reserva Inventory;
7. registra audit/outbox en la misma transacción orquestada.


Payment modes/commercial modes se modelan sin confundir dominios: CASH, LAYAWAY, EXTERNAL_FINANCING, CP_CREDIT y COD cuando corresponda a cobro contra entrega. CP_CREDIT crea solicitud en Credit por contrato/evento futuro; no duplica underwriting en Sales.


9.3 Apartado
`layaway_contracts` y `layaway_schedule` modelan el producto comercial. La mercancía usa reserva contractual. El modelo puede registrar initial_amount, financed_principal comercial, term, scheduled amounts e interest terms si el producto los usa, pero su activación productiva con interés queda sujeta a revisión jurídica. Apartado no crea Credit Application por defecto.


9.4 External Financing
`external_financing_requests` registra provider/integration reference, estado y resultado de Kualtos u otro proveedor. Underwriting sigue fuera de CYPMBX para esa modalidad.


9.5 Fulfillment
Se introduce una frontera explícita que corrige el acoplamiento legacy factura→stock. Billing Invoice NO modifica stock directamente. `sales.fulfillments` representa la orden de cumplimiento/entrega de mercancía; al confirmarse el despacho físico, Inventory consume reserva y crea SALE_OUT. Para una venta de entrega inmediata, Invoice y Fulfillment pueden ocurrir consecutivamente dentro del mismo workflow, pero siguen siendo hechos separados y auditables. Para Apartado, fulfillment puede ocurrir mucho después de facturación/registro comercial.


10. BILLING — DISEÑO TARGET
Tablas principales:
• billing.fiscal_document_types
• billing.fiscal_sequences
• billing.fiscal_authorizations
• billing.invoices
• billing.invoice_lines
• billing.invoice_serial_links
• billing.adjustment_documents
• billing.payments
• billing.payment_tenders
• billing.payment_applications
• billing.payment_reversals


10.1 Invoice
Factura solo nace desde Sales Order. Vendedor no puede emitir. Emisión requiere permiso de Caja/Billing. Una factura ISSUED queda inmutable en contenido fiscal/económico. Correcciones se realizan mediante Adjustment Document, void/reversal autorizado o documento fiscal posterior según regla vigente.


10.2 Fiscal
Billing queda e-CF/DGII ready, pero tipos, secuencias y activación productiva exacta permanecen bloqueados por EXT-002. No se inventan NCF/e-CF. `fiscal_sequences` no reutiliza number_sequences general para numeración regulada.


10.3 Payments
`billing.payments` representa el acto de cobro/recepción; `payment_tenders` permite múltiples medios de pago dentro del mismo cobro. Estados principales: RECEIVED, VERIFIED, REJECTED, REVERSED. Finance añade la dimensión RECONCILED en su propio dominio.
Payment Application permite distribuir monto verificado sobre una o más facturas. La suma aplicada nunca excede el monto válido/verificado. `invoice.payment_status` no es una segunda verdad editable; se deriva de invoices + applications + reversals.


10.4 Payment evidence
Comprobantes viven en Documents/Storage; Billing guarda file/version references. La validación de Caja debe registrar verified_by/verified_at y audit. Reversos son append-only y requieren autorización según política.


11. AFTER-SALES — DISEÑO TARGET
Tablas principales:
• after_sales.warranty_cases
• after_sales.return_cases
• after_sales.return_lines
• after_sales.case_events
• after_sales.supplier_recovery_links


Warranty Case referencia Party, Invoice/Line, Product y Serial cuando aplique. Return Case puede originar:
• Inventory CUSTOMER_RETURN;
• Billing credit/adjustment document;
• nueva reserva/fulfillment si existe reemplazo;
• Supplier Warranty/Recovery en Procurement.
Estas consecuencias se ejecutan por commands/events, nunca por escrituras cross-domain directas.


12. REGLAS DE INMUTABILIDAD
Inmutables al publicarse/confirmarse:
• inventory.cost_versions;
• inventory.stock_movements + lines POSTED;
• bp.profile_versions publicadas;
• bp.price_levels materializados de versión;
• bp.cost_simulations/sales_tracking/supplier_analysis publicados;
• commercial.production_events POSTED;
• supplier quotations cerradas, sourcing snapshots/performance snapshots publicados;
• quotation_versions ISSUED y sus líneas;
• invoice ISSUED y líneas;
• payments VERIFIED salvo reversal;
• after-sales case_events.


13. ÍNDICES TRANSVERSALES 2C
Todo FK relevante debe estar indexado. Además:
• product: business_unit + sku; status/category;
• stock: warehouse + product; active reservations by warehouse/product/expires_at;
• serial: business_unit/product/serial_number; status/current warehouse;
• movement: business_unit + occurred_at; source refs; idempotency;
• procurement: supplier/product/status, open POs, receipts by order/status, sourcing runs/status;
• BP: active assignment by product, profile/version, price authorization operation/idempotency/status;
• seller/goals: seller/status, goal scope/period;
• quotes/orders: party, seller, status, created_at; accepted version; idempotency;
• billing: invoice number, sales_order, party/status; payments status/date; tender external reference; applications invoice/payment;
• after-sales: party/status, invoice/serial, open cases.


14. IDEMPOTENCIA OBLIGATORIA
Commands críticos usan `events.idempotency_keys` y unique business guards. Mínimo:
• create/post inventory movement;
• create/consume/release reservation;
• create/approve Purchase Order;
• confirm Goods Receipt;
• issue/consume BP authorization;
• create quotation version;
• create Sales Order from quotation;
• issue invoice;
• receive/verify/reverse payment;
• confirm fulfillment;
• create return/warranty consequences.


15. SEGURIDAD
Schemas 2C no se exponen directamente al Data API. El browser consume API/backend y vistas/RPC del schema `api` cuando estén aprobadas. Las escrituras de Inventory, Procurement, BP, Billing y movimientos de After-Sales son server-side. RLS/grants permanecen defense-in-depth. Ningún frontend puede usar service_role.


16. CORRECCIONES EXPLÍCITAS AL AS-IS
C2C-001: `sales.customers` → ELIMINADO COMO TARGET; CUSTOMER/Party central.
C2C-002: `sales.invoices`, `sales.payments`, fiscal tables → MOVIMIENTO LÓGICO A BILLING.
C2C-003: customer `ORDENES_COMPRA` → SALES ORDER; Purchase Order reservado a Procurement.
C2C-004: quotations actuales sin versión física → identidad + immutable versions.
C2C-005: invoice→stock directo → separado mediante Fulfillment + Inventory movement.
C2C-006: Procurement credit obligations/payments → Finance payable/settlement en fase Finance.
C2C-007: BP legacy price exceptions debajo del límite → LEGACY, no camino activo.
C2C-008: reservation por fila producto → header + lines con lifecycle consistente.
C2C-009: payment único método → payment header + tenders para multi-method.
C2C-010: invoice payment_status editable → proyección derivada.


17. DEPENDENCIAS CON FASES FUTURAS
PEOPLE: seller employee, incentives→payroll.
FINANCE: payables, receivables, treasury, reconciliation, ledger postings.
LOGISTICS/MBX: shipping quote, delivery request, POD, COD.
CREDIT: CP Credit application/decision/loan.
CRM: opportunity→quotation y post-sale context.
No se crean placeholders que pretendan ser SoR de esos dominios; solo FK/contract references donde la dependencia sea estable y el schema ya exista en diseño.


18. MIGRACIÓN AS-IS → TARGET
Inventory: reutilizar gran parte de constraints y modelos existentes, normalizando company→legal/business scopes y reservation header/lines.
Procurement: reutilizar supplier, sourcing, PO, receipt, incidents, warranties; retirar ownership monetario.
BP: reutilizar perfiles/versiones/levels/auth/modeling; no migrar price exceptions como capacidad activa.
Commercial: reutilizar seller/goals/production; agregar reglas/cálculos de incentivo target.
Sales: reemplazar customer master por party; versionar quotations; normalizar Sales Order y fulfillment.
Billing: extraer invoice/fiscal/payment de sales y mejorar multi-tender/application/reversal.
After-Sales: implementar como dominio explícito, enlazando capacidades de garantía/devolución hoy dispersas.


19. NO-GO 2C
• No crear Product master en CRM/Credit/MBX.
• No crear Customer master en Sales.
• No mover ledger financiero a Procurement/Billing.
• No permitir precio fuera de BP.
• No hacer stock negativo.
• No editar movimientos/invoices/payments confirmados.
• No convertir Invoice en evento físico de inventario.
• No confundir Apartado con CP Credit.
• No habilitar fiscal productivo sin definición DGII.
• No crear DDL todavía en proyectos actuales.


20. DEFINITION OF DONE FASE 2C
✓ dominios y tablas target cerrados;
✓ correcciones AS-IS→TARGET cerradas;
✓ columnas/constraints/índices documentados en 09A;
✓ state machines/commands/events/idempotencia documentados en 09B;
✓ fronteras Customer/Finance/Credit/Logistics definidas;
✓ flujo Quote→Order→Billing→Fulfillment definido;
✓ inventory invariants cerradas;
✓ Procurement↔Finance ownership resuelto;
✓ BP authority preservada;
✓ Apartado separado de Credit;
✓ After-Sales integrado sin cross-domain writes;
✓ sin infraestructura modificada.


21. SIGUIENTE FASE
FASE 2D — DISEÑO FÍSICO PEOPLE / WORKFORCE + PAYROLL.
Después de People se diseña FINANCE, porque Payroll produce obligaciones que Finance debe desembolsar y contabilizar.
IMPLEMENTATION CHECKPOINT — 18 OCT 2026 — PROCUREMENT DEV
FASE 2C permanece diseño canónico; implementación FASE 4 Procurement cerrada técnicamente en DEV sobre ese diseño.
GitHub: `feat/4-commerce-core`, PR #2 DRAFT, head `b8968c6f37abfff6be5aa370d6af068a7abb4c29`; CI/rebuild PASS; deploy run `39164073891` SUCCESS.
Supabase DEV: migrations 030–033; 23 tablas `procurement`, todas con RLS; command/security surface verificada; permisos `PROCUREMENT.READ/MANAGE/ORDER/APPROVE/RECEIVE` sembrados; `api.procurement_open_orders` disponible; Security Advisor sin hallazgos.
Boundaries confirmados: Party sigue en Customer; Product/stock en Inventory; Procurement no crea `credit_obligations`/`credit_payments` target ni ledger monetario; Finance conserva payable/settlement/treasury/GL. Goods Receipt confirma recepción física mediante Inventory.
Performance Advisor reporta optimizaciones pendientes no bloqueantes para DEV (FK sin índice, índices sin uso y políticas permisivas múltiples); se difieren a hardening/performance antes de Production.
Siguiente subdominio de implementación: BP/Pricing


IMPLEMENTATION CHECKPOINT — 18 OCT 2026 — BP/PRICING DEV
FASE 2C permanece diseño canónico; implementación FASE 4 BP/Pricing cerrada técnicamente en DEV sobre ese diseño.
GitHub: `feat/4-commerce-core`, PR #2 DRAFT, head `2215a26d2a236d1b8b9667c6c5c41bcdeceaa0cb`; CI/rebuild run `39164762839` SUCCESS. Migrations 034–036 + seed técnico 004 certificados.
Deploy DEV run `39165121024`, job `117786336297`: SUCCESS; dry-run/apply, seeds, Foundation/Inventory/Procurement/BP/SECURITY DEFINER assertions y migration evidence PASS.
Supabase DEV `gwnnahptuxmgnrmzvodb`: migrations 034–036 aplicadas; 10 tablas `bp`, RLS 10/10; 27 permisos BP activos; browser sin grants directos; API curada `api.bp_product_prices(uuid,uuid,integer)` verificada; Security Advisor sin hallazgos; `bp.price_exceptions` legacy no fue creada.
Reglas preservadas: P1–P5 sin autorización adicional, P6–P8 Líder, P9–P10 Gerencia; published profile versions y snapshots finales inmutables; price authorizations idempotentes, operation-scoped y single-use.
Performance Advisor conserva optimizaciones no bloqueantes para DEV (FK sin índice, índices sin uso, políticas permisivas múltiples), diferidas a hardening/performance antes de Production.
Siguiente subdominio de implementación: Commercial..




IMPLEMENTATION CHECKPOINT — 18 OCT 2026 — COMMERCIAL DEV
FASE 2C permanece diseño canónico; implementación FASE 4 Commercial cerrada técnicamente en DEV sobre ese diseño.
GitHub: `feat/4-commerce-core`, PR #2 DRAFT, head `bfd661b164822f5f6c9c887eac0af403d21af455`; CI/security/db-validate PASS. Migrations 037–039 + seed técnico 005 + `verify_commercial.sql` + SECURITY DEFINER gate certificados.
Deploy DEV run `39166662846`, job `117790918860`: SUCCESS; migrations, seeds, assertions y migration evidence completados.
Supabase DEV `gwnnahptuxmgnrmzvodb`: migrations 037–039 aplicadas; 6 tablas `commercial`, RLS 6/6; 10 permisos Commercial activos y 10 enlaces Super Admin; 4 command functions SECURITY DEFINER; 0 browser grants; Security Advisor sin hallazgos.
Reglas preservadas: Production Events append-only con reversal explícito; Incentive Rules publicadas inmutables; cálculos aprobados congelan snapshot; Seller Profile enlaza IAM y mantiene `employee_id` como referencia contractual hasta People.
Siguiente subdominio de implementación: Sales Quotations.




IMPLEMENTATION CHECKPOINT — 18 OCT 2026 — SALES QUOTATIONS DEV
Unidad cerrada en DEV sobre feat/4-commerce-core.
Head: c4ccdb2ae3581f23e48339f4c8ffae7aeb7f407d.
CI certificado: ci SUCCESS; security SUCCESS; db-validate 39168235978 SUCCESS.
Deploy DEV: deploy-dev-database #8 SUCCESS.
Implementación aplicada: migrations 040_sales_quotations_core, 041_sales_quotation_commands, 042_sales_quotation_security_api.
Modelo live: sales.quotations, sales.quotation_versions, sales.quotation_version_lines; 3/3 RLS.
Lifecycle protegido: quotation ACTIVE/CANCELLED/CONVERTED; version DRAFT/ISSUED/SUPERSEDED/CANCELLED; versión ISSUED inmutable; quote no reserva stock.
Integración BP: emisión revalida assignment/profile/price y authorization cuando corresponde.
Command surface: create_quotation, create_quotation_version, issue_quotation_version, cancel_quotation, requote. Cinco SECURITY DEFINER con search_path vacío; app_api autorizado; anon/authenticated sin EXECUTE directo.
API curada: api.my_sales_quotes para authenticated; anon sin EXECUTE.
IAM: 5 permisos SALES.QUOTATIONS.* y 5 links Super Admin.
Security Advisor: 0 findings.
Performance Advisor no limpio y diferido a hardening: 168 unindexed_foreign_keys INFO, 264 unused_index INFO, 18 multiple_permissive_policies WARN.
Siguiente unidad de implementación: Sales Orders. No se implementa aún Billing ni futuros dominios


IMPLEMENTATION CHECKPOINT — 18 OCT 2026 — SALES ORDERS DEV
FASE 2C permanece diseño canónico; implementación FASE 4 Sales Orders cerrada técnicamente en DEV sobre ese diseño.
GitHub: `feat/4-commerce-core`, PR #2 DRAFT, head certificado `de7d978639a9e92097a2de8baf51f8e7a1cbc3ea`; CI `ci`/`security`/`db-validate` SUCCESS; db-validate run `39173746154`.
Deploy DEV run `39174389316`, job `117813946161`: SUCCESS; migrations, seeds, assertions y migration evidence completados.
Supabase DEV `gwnnahptuxmgnrmzvodb`: migrations 043–045 aplicadas; `sales.sales_orders` y `sales.sales_order_lines` activas con RLS; 5 permisos `SALES.ORDERS.*` y 5 enlaces Super Admin; 4 command functions SECURITY DEFINER; 0 browser direct grants en tablas de órdenes; `api.my_sales_orders` presente; Security Advisor sin hallazgos.
Reglas preservadas: creación desde quotation_version ISSUED; revalidación Party/customer profile, seller, BP/autorización y stock; creación de snapshots y solicitud de reserva Inventory; cotización no reserva stock. No se inventaron estados/SoR de Billing, Credit, Layaway ni External Financing; `confirm_order` conserva gate hasta implementar esos contratos canónicos.
Performance Advisor no limpio y diferido a hardening: 181 `unindexed_foreign_keys` INFO, 272 `unused_index` INFO y 18 `multiple_permissive_policies` WARN.
Siguiente unidad de implementación: Billing/Fiscal foundation.
IMPLEMENTATION CHECKPOINT — 18 OCT 2026 — BILLING/FISCAL FOUNDATION DEV
FASE 2C permanece diseño canónico; implementación FASE 4 Billing/Fiscal foundation cerrada técnicamente en DEV sobre ese diseño.
GitHub: `feat/4-commerce-core`, PR #2 DRAFT / NO MERGE, head certificado `cecb134e40f5051452bc50837b293b80a31ec865`; CI `ci`/`security`/`db-validate` SUCCESS; db-validate run `39175394343`.
Deploy DEV run `39175971800` (`deploy-dev-database` #10): SUCCESS.
Supabase DEV `gwnnahptuxmgnrmzvodb`: migrations 046–048 aplicadas (`20261018230700_046_billing_fiscal_core`, `20261018230800_047_billing_invoice_core`, `20261018230900_048_billing_commands_security`); 7 tablas `billing`, 7/7 RLS; 6 permisos `BILLING.*` y 6 enlaces Super Admin; 0 browser direct grants; `api.cashier_pending_orders` disponible; 2 funciones SECURITY DEFINER en `billing` incluyendo helper de eventos y `billing.issue_invoice`.
Reglas preservadas: factura solo desde Sales Order; actor Billing/Caja autorizado; snapshots y totales desde la orden; invoice/lines emitidas inmutables; fiscal sequence dedicada; configuración productiva DGII/NCF/e-CF sigue pendiente y no se inventa; Invoice no modifica stock.
Security Advisor: 0 findings.
Performance Advisor no limpio y diferido a hardening: 207 `unindexed_foreign_keys` INFO, 283 `unused_index` INFO y 18 `multiple_permissive_policies` WARN.
Siguiente unidad de implementación: Payment application.


IMPLEMENTATION CHECKPOINT — 18 OCT 2026 — PAYMENT APPLICATION DEV
FASE 2C permanece diseño canónico; implementación FASE 4 Payment application cerrada técnicamente en DEV sobre ese diseño.
GitHub: `feat/4-commerce-core`, PR #2 DRAFT / NO MERGE, head certificado `8ab7b77ba96f064b4183db038e1372b0830ace80`; `ci` run `39176524436`, `security` run `39176524458`, `db-validate` run `39176524442` = SUCCESS.
Deploy DEV: `deploy-dev-database` #11, run `39177245931`, job `117822343197` = SUCCESS.
Supabase DEV `gwnnahptuxmgnrmzvodb`: migrations 049–051 aplicadas (`20261018232300_049_billing_payments_core`, `20261018232400_050_billing_payment_commands`, `20261018232500_051_billing_payment_security_api`); Billing 11 tablas / 11 RLS; Payment aporta 4 tablas canónicas; 6 permisos `BILLING.PAYMENTS.*` y 6 enlaces Super Admin; 5 commands SECURITY DEFINER; 0 browser direct grants; `api.billing_invoice_balances` disponible.
Reglas preservadas: payment RECEIVED/VERIFIED/REJECTED/REVERSED; multi-tender; aplicaciones explícitas sobre payment VERIFIED sin exceder monto válido ni saldo invoice; reversals append-only; estado de pago de invoice derivado; Finance mantiene la conciliación sin alterar VERIFIED en Billing.
Security Advisor: 0 findings. Performance Advisor no limpio y diferido a hardening: 216 `unindexed_foreign_keys` INFO, 290 `unused_index` INFO y 18 `multiple_permissive_policies` WARN.
Siguiente unidad de implementación: After-Sales integration.
IMPLEMENTATION CHECKPOINT — 18 OCT 2026 — AFTER-SALES INTEGRATION DEV
FASE 2C permanece diseño canónico; implementación FASE 4 After-Sales integration cerrada técnicamente en DEV sobre ese diseño.
GitHub: `feat/4-commerce-core`, PR #2 DRAFT / NO MERGE, head certificado `dbd70fd4a54dc606f8ffa09ec4de0c666452b459`; `ci` run `39178221149`, `security` run `39178221156`, `db-validate` run `39178221174` = SUCCESS.
Deploy DEV: `deploy-dev-database` run `39178651076`, job `117826530729` = SUCCESS.
Supabase DEV `gwnnahptuxmgnrmzvodb`: migrations 052–054 aplicadas (`052_after_sales_core`, `053_after_sales_commands`, `054_after_sales_security_api`); 34 tablas `after_sales`, RLS 34/34; 13 permisos `AFTER_SALES.*` y 13 enlaces Super Admin; 19 commands SECURITY DEFINER + helper privado de eventos; 0 browser direct grants; APIs `api.after_sales_queue` y `api.after_sales_case_detail` disponibles.
Boundaries canónicos preservados: After-Sales no ejecuta DML cross-domain directo; Inventory conserva stock/serial/movimientos, Procurement Supplier Warranty, Billing/Finance ajustes y dinero, Logistics rutas/entrega, Tasks tareas y Communications mensajes. Consecuencias se coordinan mediante commands/events/idempotencia.
Security Advisor: 0 findings. Performance Advisor no limpio y diferido a hardening: 352 `unindexed_foreign_keys` INFO, 299 `unused_index` INFO y 18 `multiple_permissive_policies` WARN. Migrations 052–054 están aplicadas y quedan inmutables; cualquier corrección será migration aditiva 055+.
Siguiente unidad de implementación: Foundation contracts/integration (Tasks/Audit/Customer).




IMPLEMENTATION CHECKPOINT — 19 OCT 2026 — FOUNDATION CONTRACTS/INTEGRATION DEV
FASE 2C permanece diseño canónico; implementación FASE 4 Foundation contracts/integration (Tasks/Audit/Customer) cerrada técnicamente en DEV sobre ese diseño.
GitHub: `feat/4-commerce-core`, PR #2 DRAFT / NO MERGE, head certificado `b6d91c9624e14184d54a3331baca1e7315a21780`; `ci` run `39180090164`, `security` run `39180090153`, `db-validate` run `39180090200` = SUCCESS.
Deploy DEV: run `39181213510`, job `117834160123` = SUCCESS.
Supabase DEV `gwnnahptuxmgnrmzvodb`: migration `20261019001300_055_foundation_commerce_integration` aplicada. Commerce reutiliza Foundation Tasks/Audit/Customer: `tasks.create_task` y `tasks.transition_task` permanecen SECURITY DEFINER con `search_path=''`, registran audit + outbox y enlazan el origen por domain/entity/id; app_api conserva EXECUTE y browser/public/anon/authenticated mantienen 0 grants de EXECUTE. `customer.parties` + `customer.customer_profiles` siguen como Customer SoR y no se creó Customer/Audit/Tasks paralelo.
Security Advisor: 0 findings. Performance Advisor no bloqueante: 352 `unindexed_foreign_keys` INFO, 299 `unused_index` INFO y 18 `multiple_permissive_policies` WARN; hardening pendiente antes de Production.
Restricciones: DEV only; legacy NO tocado; STAGING/PRODUCTION NO tocados; PR #1/#2 sin merge. Migrations 001–055 aplicadas quedan inmutables; cualquier corrección futura inicia en 056+.
Siguiente acción: reconciliar cierre técnico global de FASE 4 contra gates/capacidades diferidas antes de abrir la fase siguiente.
.


IMPLEMENTATION RECONCILIATION — 19 OCT 2026 — FASE 4
El orden operativo de 10 unidades está implementado/certificado en DEV hasta migration 055, pero el target físico de este documento aún no está completo. Permanecen pendientes las tablas Sales canónicas: layaway_contracts, layaway_schedule, external_financing_requests, fulfillments y fulfillment_lines, además de sus commands/lifecycles.
Verificación live: PR #2 OPEN/DRAFT/NO MERGE, head b6d91c9624e14184d54a3331baca1e7315a21780, CI/security/db-validate SUCCESS; Supabase DEV migration head 055 y las cinco tablas anteriores ausentes.
Por tanto FASE 4 NO se marca 100% cerrada todavía. Antes de FASE 5 se implementará un bloque aditivo Sales Commercial Modes + Fulfillment con migrations 056+, preservando 001–055 inmutables y la regla Invoice != movimiento físico.
Gates externos/futuros como DGII productivo, Finance ledger/reconciliation, Logistics delivery, CP Credit underwriting, Portal completo, performance hardening y governance main permanecen diferidos y no justifican duplicar SoR ni eliminar gates existentes
IMPLEMENTATION CLOSURE — 19 OCT 2026 — FASE 4 CYP / COMMERCE CORE 100% DEV
Este documento permanece como diseño canónico FROZEN_FOR_IMPLEMENTATION. La implementación FASE 4 sobre ese diseño queda cerrada técnicamente al 100% en DEV, con dependencias productivas/interdominio diferidas por diseño.
GitHub: `feat/4-commerce-core`; PR #2 OPEN / DRAFT / NO MERGE; head certificado `7032458b9b592f374f8ca005c4e28038359b45ec`; `ci` run `39184545279`, `security` run `39184545289`, `db-validate` run `39184545295` = SUCCESS. Deploy DEV run `39186681730` = SUCCESS.
Supabase DEV `gwnnahptuxmgnrmzvodb`: 60 migrations con head `20261019010800`; migrations 056–060 completan Sales Commercial Modes + Fulfillment. Las cinco tablas que estaban ausentes en la reconciliación anterior — `sales.layaway_contracts`, `sales.layaway_schedule`, `sales.external_financing_requests`, `sales.fulfillments`, `sales.fulfillment_lines` — están presentes y 5/5 tienen RLS. Verificados además 7 permisos y 7 enlaces Super Admin, 17 funciones de command surface, 0 grants directos de tablas a `anon`/`authenticated`, dos APIs curadas con `anon` bloqueado / `authenticated` permitido y dos FKs comerciales de Sales Order.
La reconciliación de diseño queda satisfecha: Layaway, External Financing y Fulfillment tienen lifecycle/commands físicos; `sales.confirm_order` aplica guards CASH/COD/EXTERNAL_FINANCING/LAYAWAY y mantiene CP_CREDIT como dependencia futura; el fulfillment consume reserva de Inventory y crea `SALE_OUT` al despacho, preservando explícitamente Invoice != movimiento físico de stock. No se duplicaron Systems of Record de Finance, Logistics, Credit ni Foundation.
Security Advisor DEV: 0 findings. Performance Advisor permanece abierto/no bloqueante: 368 `unindexed_foreign_keys` INFO, 308 `unused_index` INFO y 18 `multiple_permissive_policies` WARN; resolver en hardening/performance antes de Production.
La sección “IMPLEMENTATION RECONCILIATION — FASE 4” anterior queda conservada como evidencia histórica y SUPERSEDIDA por este cierre verificado.
Diferidos por diseño: configuración productiva DGII/NCF/e-CF; People FASE 5; Finance FASE 6; Logistics transport/delivery/POD FASE 7; CP Credit FASE 8; Portal completo; conexiones externas productivas; hardening/performance y governance `main` cuando aplique. Legacy, STAGING y PRODUCTION no fueron tocados; PR #1/#2 no fueron mergeados.
Siguiente bloque de implementación: FASE 5 — People / Workforce / Payroll, usando como autoridad 10_FASE_2D + 10A + 10B y manteniendo el orden GitHub → Supabase → Drive.
.