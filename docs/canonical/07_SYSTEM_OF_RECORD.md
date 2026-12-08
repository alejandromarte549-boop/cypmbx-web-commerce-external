# 02_SYSTEM_OF_RECORD_Y_OWNERSHIP_DEFINITIVO_CYPMBX

> Transcripción de la fuente canónica de diseño. Las referencias a infraestructura privada no constituyen credenciales ni autorización de acceso.

﻿SYSTEM OF RECORD Y OWNERSHIP DEFINITIVO — CYPMBX
Versión base: cierre FASE 1E — 18 de octubre de 2026


OBJETIVO
Definir, sin ambigüedad, qué dominio posee cada entidad y qué pueden hacer los demás módulos. A partir de este registro queda prohibido crear fuentes maestras paralelas sin ADR aprobado.


REGLA GLOBAL
OWNER/SYSTEM OF RECORD = única autoridad de creación y modificación canónica.
CONSUMER = puede leer/usar por API, proyección o evento.
SNAPSHOT = copia histórica inmutable necesaria para reproducir una transacción.
PROJECTION = vista derivada; nunca sustituye al owner.


PLATFORM / CORE
Legal Entity → PLATFORM. Empresa jurídicamente registrada.
Business Unit / Brand → PLATFORM. CYP, MBX, CP Credit u otras unidades.
Internal Location / Branch → PLATFORM. Ubicaciones internas del ecosistema.
Global Setting → PLATFORM. Solo configuración transversal.
Environment / Module Registry → PLATFORM.


IAM / IDENTITY
User → IAM.
Authentication Identity → IAM / Supabase Auth.
Role → IAM.
Permission → IAM.
User Role → IAM.
User Company/Business Unit Membership → IAM.
Session / Revocation / MFA → IAM.
Regla: ningún módulo mantiene otra identidad propia como autoridad.


CUSTOMER
Party → CUSTOMER. Raíz global persona/organización.
Person → CUSTOMER.
Organization / Business Customer → CUSTOMER.
Contact Point (phone/email) → CUSTOMER.
Customer Address → CUSTOMER.
Organization Contact Relationship → CUSTOMER.
Customer Master Profile → CUSTOMER.
Customer 360 → proyección CUSTOMER/ANALYTICS, no tabla maestra duplicada.
Regla: CYP sales.customers, MBX clients y CP Credit clients dejan de ser masters; se transforman en referencias, snapshots o perfiles de dominio.


PEOPLE / WORKFORCE
Employee → PEOPLE.
Employment / Assignment → PEOPLE.
Position / Organizational Assignment → PEOPLE.
Schedule / Workday → PEOPLE.
Leave / Day Off → PEOPLE.
Labor Incident → PEOPLE.
Employee Development → PEOPLE.
Payroll Run → PEOPLE.
Payroll Line / Deduction → PEOPLE.
Payroll Receipt → PEOPLE/DOCUMENTS; Finance ejecuta desembolso.
Employee Loan → CREDIT, no PEOPLE ni Finance.


COMMERCIAL
Seller Profile → COMMERCIAL.
Commercial Goal → COMMERCIAL.
Commercial Production Event → COMMERCIAL.
Seller Performance → COMMERCIAL/ANALYTICS.
Commercial Incentive Calculation → COMMERCIAL.
Payroll Inclusion of Incentive → PEOPLE.
Payment of Incentive → FINANCE.


CRM
Prospect Commercial Context → CRM.
Opportunity → CRM.
Opportunity Stage → CRM.
Opportunity Stage History → CRM.
Opportunity Assignment → CRM.
Lead Source / Campaign / Attribution → CRM.
CRM Activity → CRM.
Next Action / Commercial Follow-up → CRM, ejecutado sobre TASKS.
Loss Reason / Reactivation → CRM.
Post-sale commercial follow-up → CRM.
Regla: CRM no posee invoice, stock, product, payment, loan ni delivery.


COMMUNICATIONS
WhatsApp Account/Number → COMMUNICATIONS.
Email Channel → COMMUNICATIONS.
Conversation → COMMUNICATIONS.
Message → COMMUNICATIONS.
Message Delivery Status → COMMUNICATIONS.
Provider Webhook Event → COMMUNICATIONS.
Media Metadata → COMMUNICATIONS/DOCUMENTS.
Conversation Commercial Meaning → CRM.
Credit Communication Meaning → CREDIT.
Logistics Communication Meaning → MBX.
Regla: la infraestructura de canal es común; el dominio define el significado.


TASKS
Task Record → TASKS.
Task State / Due Date / Owner / Progress → TASKS.
Reminder / Escalation → TASKS.
Task Type / Business Rule → dominio solicitante.
Ejemplos: CRM seguimiento; Credit cobranza; Finance conciliación; Inventory conteo; MBX operación.


INVENTORY / COMMERCE
Product → INVENTORY/COMMERCE.
Product Category → INVENTORY.
Unit of Measure → INVENTORY.
Warehouse → INVENTORY.
Stock Balance → INVENTORY.
Lot → INVENTORY.
Serial → INVENTORY.
Inventory Movement → INVENTORY.
Transfer → INVENTORY.
Stock Count → INVENTORY.
Inventory Reservation → INVENTORY.
Regla: stock disponible = on-hand menos reservas activas válidas.
Regla: inventario negativo prohibido salvo corrección formal que no deje saldo negativo final.


PROCUREMENT
Supplier → PROCUREMENT.
Supplier Product/Commercial Relationship → PROCUREMENT.
Supplier Quotation → PROCUREMENT.
Purchase Order → PROCUREMENT.
Purchase Order Line → PROCUREMENT.
Goods Receipt → PROCUREMENT.
Supplier Incident → PROCUREMENT.
Supplier Warranty → PROCUREMENT.
Supplier Commercial Obligation Origin → PROCUREMENT.
Supplier Payable / Financial Settlement → FINANCE.


BP / PRICING
BP Profile → BP.
BP Profile Version → BP.
Product Assignment → BP.
Price Level → BP.
Price Authorization → BP.
Price Exception within permitted policy → BP.
Regla: nadie aprueba precio fuera de BP.


SALES / COMMERCE
Sales Quotation → SALES.
Quotation Line → SALES.
Quotation Version History → SALES.
Sales Order → SALES.
Sales Order Line → SALES.
Commercial Modality → SALES.
Layaway / Apartado Contract → SALES/LAYAWAY.
Layaway Commercial Schedule → SALES/LAYAWAY.
Layaway Inventory Hold → INVENTORY, referenciado por SALES.
External Financing Request Reference (ej. Kualtos) → SALES/INTEGRATIONS.
Regla terminológica: órdenes del cliente son Sales Orders / Órdenes de Venta. Purchase Order se reserva para Procurement.


BILLING / FISCAL
Invoice → BILLING. Base funcional existente: sales.invoices.
Invoice Line → BILLING.
Invoice Serial Snapshot → BILLING/INVENTORY reference.
Fiscal Document Type → BILLING/FISCAL.
Fiscal Authorization → BILLING/FISCAL.
Credit Note / Debit Note / Reversal Document → BILLING/FISCAL.
Payment Application to Invoice → BILLING.
Invoice Payment Status → proyección derivada de pagos/reversos válidos; no editable manualmente.
Regla: factura solo nace desde Sales Order según decisión vigente.
Regla: vendedor no emite factura; Caja valida/emite conforme permisos.


FINANCE
Chart of Accounts → FINANCE.
Financial Account / Fund / Cash / Bank → FINANCE.
General Ledger Entry → FINANCE.
Journal / Posting → FINANCE.
Financial Movement → FINANCE.
Accounts Payable → FINANCE.
Accounts Receivable Financial View → FINANCE.
Expense → FINANCE.
Bank Reconciliation → FINANCE.
Financial Period → FINANCE.
Period Close/Reopen → FINANCE.
Treasury Distribution → FINANCE.
Payment Financial Confirmation/Reconciliation → FINANCE.
Regla: movimientos confirmados son inmutables; corrección por reverso/ajuste.
Regla: Finance registra el efecto monetario de Billing, MBX, Credit, Payroll y Procurement; no absorbe su lógica funcional.


CREDIT / CP CREDIT
Credit Application → CREDIT.
Application Product Snapshot → CREDIT; product master permanece en INVENTORY.
Applicant Credit Snapshot → CREDIT; customer master permanece en CUSTOMER.
Guarantor Credit Relationship → CREDIT.
Risk Rule / Version → CREDIT.
Score Model / Run / Detail → CREDIT.
Capacity Assessment → CREDIT.
Fraud/Exclusion Result → CREDIT.
Credit Recommendation → CREDIT.
Credit Decision → CREDIT.
Approval Condition / Override → CREDIT.
Loan → CREDIT.
Loan Contract / Rule Snapshot → CREDIT.
Installment → CREDIT.
Loan Balance → CREDIT.
Credit Payment Allocation → CREDIT.
Early Payoff Quote → CREDIT.
Delinquency → CREDIT.
Collection Case → CREDIT.
Collection Action / Promise / Agreement → CREDIT.
Regla: Credit determina principal/interés/mora/cuota/saldo; Finance determina caja/banco/ledger.


MBX / LOGISTICS
Logistics Customer Context → MBX snapshot/reference; customer master en CUSTOMER.
Move/Shipment Inventory → MBX. No confundir con stock comercial CYP.
Logistics Catalog/Service → MBX.
Logistics Quote / Pricing → MBX.
Reservation / Slot / Capacity → MBX.
Logistics Operation → MBX.
Route → MBX.
Route Stop → MBX.
Fleet Vehicle → MBX.
Driver Logistics Assignment → MBX; employee master en PEOPLE.
Delivery → MBX.
Proof of Delivery → MBX/DOCUMENTS.
Incident/Evidence Logistics → MBX.
COD Operational Custody State → MBX.
COD Financial Posting / Cash Receipt → FINANCE.
Regla: MBX no mantiene un segundo ledger general ni otro Customer master.


AFTER-SALES
Customer Warranty Case → AFTER-SALES.
Return / Exchange Case → AFTER-SALES.
Warranty Evidence → AFTER-SALES/DOCUMENTS.
Supplier Warranty Recovery → PROCUREMENT.
Customer communication context → CRM/COMMUNICATIONS.


AUDIT
Audit Event → AUDIT global.
Regla: append-only/inmutable según diseño.
Debe registrar actor, entidad, acción, timestamp, empresa/unidad, sesión, request_id, correlation_id, módulo y before/after cuando corresponda. No secretos.


DOCUMENTS
File Metadata → DOCUMENTS.
Operational Binary File → Supabase Storage.
Architecture / ADR / Governance Document → Google Drive.
Signed Contract / Closed Evidence → inmutable/versionado mediante supersession.


ANALYTICS
Dashboard/KPI/Funnel/Profitability → ANALYTICS.
Todos son derivados de SoR; no pueden modificar datos fuente.


INTEGRATIONS
Meta/WhatsApp Adapter → INTEGRATIONS + COMMUNICATIONS.
DGII Adapter → INTEGRATIONS + BILLING/FISCAL.
Kualtos/External Financing Adapter → INTEGRATIONS + SALES.
Bank Adapter → INTEGRATIONS + FINANCE.
Email Provider Adapter → INTEGRATIONS + COMMUNICATIONS.


DUPLICIDADES RESUELTAS
1. CYP/SGF/MBX/CP Users → IAM central.
2. Roles/Permissions locales → IAM central.
3. CYP Sales Customer / MBX Client / CP Client / CRM Contact → CUSTOMER/Party global.
4. Audits locales → AUDIT global.
5. Notifications locales → COMMUNICATIONS/Notifications central.
6. Tasks locales → TASKS central con semántica por dominio.
7. Product master en múltiples módulos → INVENTORY/COMMERCE único.
8. MBX inventory de bienes movidos NO es duplicado de CYP stock.
9. Credit Loan NO es duplicado de Finance Treasury Loan.
10. Billing Payment Application NO es duplicado de Finance Ledger Posting.
11. MBX COD custody NO es duplicado de Finance cash posting.
12. Customer Warranty NO es Supplier Warranty.
13. CRM Opportunity NO es Sales Order.
14. Inventory Reservation NO es Layaway Contract.
15. Layaway NO es CP Credit Loan.


REGLA DE CAMBIO
Cualquier propuesta futura que cree otra fuente maestra de una entidad incluida aquí debe detenerse y elevarse mediante ADR antes de implementarse.