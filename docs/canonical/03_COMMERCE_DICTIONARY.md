# 09A_DICCIONARIO_FISICO_COMMERCE — COLUMNAS_CONSTRAINTS_INDICES

> Transcripción de la fuente canónica de diseño. Las referencias a infraestructura privada no constituyen credenciales ni autorización de acceso.

﻿09A — DICCIONARIO FÍSICO COMMERCE CORE
FASE 2C — COLUMNAS, CONSTRAINTS E ÍNDICES
Versión 1.0 — 18 de octubre de 2026
Estado: DISEÑO CANÓNICO. Tipos monetarios `numeric(20,4)` salvo precisión fiscal específica. IDs técnicas UUID. Timestamps `timestamptz` UTC.


REGLAS COMUNES
• Tablas maestras editables: id, status, created_at/by, updated_at/by, version_no cuando aplique.
• Tablas inmutables: created_at/by + claves de snapshot; UPDATE/DELETE revocados o bloqueados al estado final.
• FKs cross-domain RESTRICT/NO ACTION.
• `legal_entity_id`, `business_unit_id`, `location_id` se usan según scope; no se reutiliza el antiguo `company_id` ambiguo.
• Dinero siempre incluye currency_code cuando no sea implícito por documento.
• Toda business key visible tiene UNIQUE por scope.


1. INVENTORY


inventory.product_categories
Columnas: id; business_unit_id; parent_category_id nullable; code; name; description; status; sort_order; created/updated.
Constraints: code/name no vacíos; parent != self; status ACTIVE/INACTIVE; unique(business_unit_id,code).
Índices: parent_category_id; business_unit_id,status.


inventory.units_of_measure
Columnas: id; code; name; symbol; decimal_allowed; precision_scale; status; created/updated.
Constraints: code unique global; precision_scale 0..6; status ACTIVE/INACTIVE.


inventory.products
Columnas: id; business_unit_id; category_id; uom_id; sku; name; description; product_type; serialized; lot_tracked; tax_category_code nullable; status; metadata; created/updated; version_no.
Constraints: product_type STOCK/SERVICE/NON_STOCK; SERVICE => serialized=false y lot_tracked=false; sku/name no vacíos; unique(business_unit_id,sku).
Índices: category_id,status; lower(name); business_unit_id,product_type,status.


inventory.warehouses
Columnas: id; legal_entity_id; business_unit_id; location_id nullable; code; name; warehouse_type; status; allows_sales; allows_receipts; created/updated.
Constraints: type STANDARD/TRANSIT/QUARANTINE/RETURNS; unique(business_unit_id,code).
Índices: location_id; business_unit_id,status.


inventory.cost_versions
Columnas: id; product_id; cost_type; amount; currency_code; effective_at; source_domain; source_entity_type; source_entity_id; created_at/by.
Constraints: amount>=0; cost_type ACTUAL/LANDED/STANDARD/REFERENCE; unique(product_id,cost_type,effective_at); immutable.
Índices: product_id,effective_at desc.


inventory.lots
Columnas: id; product_id; lot_code; manufactured_on nullable; expires_on nullable; status; created/updated.
Constraints: expires_on>=manufactured_on cuando ambos; status ACTIVE/EXHAUSTED/BLOCKED/EXPIRED; unique(product_id,lot_code).
Índices: product_id,status,expires_on.


inventory.serials
Columnas: id; product_id; serial_number; lot_id nullable; current_warehouse_id nullable; status; origin_supplier_id nullable; origin_receipt_line_id nullable; origin_unit_cost nullable; currency_code nullable; created/updated; version_no.
Constraints: serial_number no vacío; cost/currency ambos null o ambos presentes; status AVAILABLE/RESERVED/IN_TRANSIT/SOLD/RETURNED/DAMAGED/SCRAPPED; product debe serialized=true; unique(product_id,serial_number).
Índices: current_warehouse_id,status; product_id,status.


inventory.serial_history
Columnas: id; serial_id; from_status nullable; to_status; from_warehouse_id nullable; to_warehouse_id nullable; movement_id nullable; source_domain; source_entity_type; source_entity_id; occurred_at; actor_user_id nullable; metadata.
Constraints: append-only; to_status válido.
Índices: serial_id,occurred_at; movement_id.


inventory.stock_movements
Columnas: id; legal_entity_id; business_unit_id; movement_type; status; movement_number; occurred_at; source_domain; source_entity_type; source_entity_id; reverses_movement_id nullable; reason; idempotency_key; created_at/by.
Constraints: status POSTED/REVERSED; movement_type INITIAL/RECEIPT_IN/SALE_OUT/TRANSFER_OUT/TRANSFER_IN/ADJUSTMENT_POSITIVE/ADJUSTMENT_NEGATIVE/CUSTOMER_RETURN/SUPPLIER_RETURN/WRITE_OFF/REVERSAL; REVERSAL requiere reverses; no self reversal; unique(business_unit_id,idempotency_key); unique(business_unit_id,movement_number); POSTED immutable.
Índices: occurred_at; source_domain/source_entity; reverses_movement_id.


inventory.stock_movement_lines
Columnas: id; movement_id; line_no; product_id; warehouse_id; lot_id nullable; serial_id nullable; quantity_delta; unit_cost_snapshot nullable; currency_code nullable; metadata.
Constraints: quantity_delta<>0; unit cost>=0; cost/currency paired; unique(movement_id,line_no); serial product debe coincidir; serial line quantity abs=1 cuando serialized.
Índices: product_id,warehouse_id; serial_id; lot_id.


inventory.stock_balances
Columnas: id; product_id; warehouse_id; on_hand_qty; reserved_qty; in_transit_qty; last_movement_id nullable; updated_at; version_no.
Constraints: cantidades>=0; reserved_qty<=on_hand_qty; unique(product_id,warehouse_id); no DML directo del browser; modificación únicamente por funciones/servicio Inventory.
Índices: warehouse_id,product_id; product_id; partial available where on_hand_qty>reserved_qty.


inventory.reservations
Columnas: id; business_unit_id; party_id nullable; reservation_type; status; source_domain; source_entity_type; source_entity_id; expires_at nullable; created_at/by; updated_at/by; released_at/by nullable; consumed_at nullable; reason nullable; idempotency_key; version_no.
Constraints: type TEMPORARY_SALE/LAYAWAY/MANUAL_APPROVED; status ACTIVE/CONSUMED/RELEASED/EXPIRED/CANCELLED; TEMPORARY_SALE ACTIVE requiere expires_at>created_at; terminal states no regresan; unique(business_unit_id,idempotency_key).
Índices: status,expires_at; source_domain/entity; party_id,status.


inventory.reservation_lines
Columnas: id; reservation_id; line_no; product_id; warehouse_id; lot_id nullable; serial_id nullable; quantity; consumed_qty default0.
Constraints: quantity>0; consumed 0..quantity; unique(reservation_id,line_no); para serial quantity=1; partial unique(serial_id) where serial_id is not null, reforzado contra reservas ACTIVE por servicio/índice auxiliar según implementación.
Índices: warehouse_id,product_id; reservation_id.


inventory.transfer_orders
Columnas: id; business_unit_id; transfer_number; source_warehouse_id; destination_warehouse_id; status; requested_at/by; approved_at/by nullable; dispatched_at nullable; received_at nullable; idempotency_key; created/updated.
Constraints: source<>destination; statuses DRAFT/REQUESTED/APPROVED/IN_TRANSIT/RECEIVED/CANCELLED; unique(business_unit_id,transfer_number); unique(business_unit_id,idempotency_key).


inventory.transfer_order_lines
Columnas: id; transfer_order_id; line_no; product_id; lot_id nullable; requested_qty; dispatched_qty; received_qty.
Constraints: requested>0; 0<=received<=dispatched<=requested; unique(order,line_no).


inventory.stock_counts
Columnas: id; warehouse_id; count_number; status; snapshot_at; created_by; started_at; review_at; posted_at/by nullable; adjustment_movement_id nullable; notes; version_no.
Constraints: DRAFT/IN_PROGRESS/REVIEW/POSTED/CANCELLED; POSTED requiere movement; unique(warehouse,count_number).


inventory.stock_count_lines
Columnas: id; stock_count_id; line_no; product_id; lot_id nullable; serial_id nullable; expected_qty; counted_qty nullable; variance_qty generated/derived; reason nullable.
Constraints: expected>=0; counted>=0; unique(count,line_no).


2. PROCUREMENT


procurement.suppliers
Columnas: id; business_unit_id; party_id; supplier_code; status; payment_terms_days; default_payment_mode; preferred; risk_flag; notes; created/updated; version_no.
Constraints: status ACTIVE/INACTIVE/BLOCKED; terms>=0; mode CASH/CREDIT/CONSIGNMENT; unique(business_unit_id,supplier_code); unique(business_unit_id,party_id) para perfil activo según política.
Índices: party_id; business_unit_id,status.


procurement.supplier_products
Columnas: id; supplier_id; product_id; supplier_sku nullable; status; min_order_qty; order_multiple; lead_time_days nullable; availability_status; warranty_terms; performance_cache jsonb no autoritativo; created/updated.
Constraints: min>=0; multiple>0; availability AVAILABLE/ON_ORDER/OUT_OF_STOCK/UNAVAILABLE; unique(supplier_id,product_id).


procurement.supplier_quotations
Columnas: id; supplier_id; quotation_number; quoted_at; valid_until nullable; currency_code; purchase_mode; status; source_type; document_file_id nullable; created_at/by.
Constraints: valid_until>=quoted_at; mode CASH/CREDIT/CONSIGNMENT; status DRAFT/RECEIVED/ACCEPTED/REJECTED/EXPIRED/CANCELLED; source MANUAL/SUPPLIER_OFFER/IMPORT/NEGOTIATION/SYSTEM; unique(supplier_id,quotation_number) cuando número presente.


procurement.supplier_quotation_lines
Columnas: id; supplier_quotation_id; line_no; supplier_product_id; product_id; unit_cost; min_qty; lead_time_days nullable; availability_status; notes.
Constraints: unit_cost>=0; min_qty>=0; unique(quotation,line_no).


procurement.supplier_price_tiers
Columnas: id; supplier_quotation_line_id; quantity_from; quantity_to nullable; unit_cost; status.
Constraints: from>0; to>=from; cost>=0; ranges no deben solaparse dentro de una línea activa (validado por service/exclusion constraint si se implementa range).


procurement.purchase_recommendations
Columnas: id; business_unit_id; product_id; warehouse_id nullable; recommendation_type; recommended_qty; target_unit_cost nullable; recommended_supplier_id nullable; status; snapshot_data jsonb; generated_at; reviewed_at/by nullable; expires_at nullable; source_model_version; version_no.
Constraints: qty>=0; cost>=0; status NEW/REVIEWED/APPROVED/REJECTED/EXECUTED/EXPIRED.


procurement.sourcing_runs
Columnas: id; business_unit_id; run_type; status; started_at; completed_at nullable; triggered_by nullable; input_snapshot jsonb; result_summary jsonb; idempotency_key nullable.
Constraints: completed>=started; type RECOMMENDATION/WEEKLY_CONSIGNMENT/WEEKLY_CREDIT/NO_SUPPLIER/MANUAL; status RUNNING/COMPLETED/FAILED/CANCELLED.


procurement.sourcing_candidates
Columnas: id; sourcing_run_id; purchase_recommendation_id nullable; product_id; supplier_id; supplier_product_id; quoted_unit_cost nullable; viable_unit_cost nullable; suggested_qty nullable; lead_time_days nullable; availability_status; purchase_mode; performance_score nullable; confidence_pct nullable; recommendation_score nullable; candidate_rank nullable; snapshot_data jsonb; created_at.
Constraints: nonnegative metrics; scores 0..100; immutable after run COMPLETED; unique(run,product,supplier).


procurement.sourcing_allocations
Columnas: id; sourcing_run_id; purchase_recommendation_id nullable; product_id; supplier_id; supplier_product_id; allocation_rank; allocated_qty; effective_unit_cost; total_cost; purchase_mode; score snapshots; created_at/by.
Constraints: rank>0; qty>0; costs>=0; unique(run,product,rank); immutable.


procurement.sourcing_recalculation_passes
Columnas: id; sourcing_run_id; purchase_recommendation_id nullable; product_id; pass_no; quantity_input; quantity_output; effective_unit_cost nullable; lead_time_days nullable; reason; created_at/by.
Constraints: pass 1..3 baseline; qty>=0; unique(run,product,pass); immutable.


procurement.approval_policies
Columnas: id; business_unit_id; policy_code; currency_code; min_amount; max_amount nullable; required_permission_code; required_approvals default1; segregation_required; status; valid_from/to; version_no; created/updated.
Constraints: amounts>=0; max>=min; approvals>=1; non-overlap por scope/currency/version validada al publicar.


procurement.purchase_orders
Columnas: id; legal_entity_id; business_unit_id; supplier_id; destination_warehouse_id; order_number; order_date; expected_date nullable; currency_code; payment_mode; status; subtotal; discount_amount; tax_amount; total; payment_terms_snapshot jsonb; source_recommendation_id nullable; idempotency_key; submitted_at/by; approved_at nullable; closed_at nullable; created/updated; version_no.
Constraints: amounts>=0; expected>=order_date; mode CASH/CREDIT/CONSIGNMENT; status DRAFT/SUBMITTED/APPROVED/PARTIALLY_RECEIVED/RECEIVED/CANCELLED/CLOSED; approved+ states requieren approval history suficiente; unique(business_unit_id,order_number); unique(business_unit_id,idempotency_key).


procurement.purchase_order_lines
Columnas: id; purchase_order_id; line_no; product_id; supplier_product_id nullable; quantity_ordered; unit_cost; discount_amount; tax_amount; promised_lead_days nullable; description_snapshot; metadata.
Constraints: qty>0; costs/discount/tax>=0; unique(order,line_no).


procurement.purchase_order_approvals
Columnas: id; purchase_order_id; policy_id; approval_level; decision; decided_by; decided_at; reason; snapshot_amount; currency_code.
Constraints: decision APPROVED/REJECTED; append-only; unique(order,approval_level,decided_by) según policy.


procurement.goods_receipts
Columnas: id; purchase_order_id; warehouse_id; receipt_number; status; received_at; received_by; confirmed_at/by nullable; inventory_movement_id nullable; idempotency_key; notes; created/updated.
Constraints: DRAFT/CONFIRMED/CANCELLED/REVERSED; CONFIRMED requiere movement+confirmed fields; unique(receipt_number por business scope); unique(idempotency); inventory_movement unique.


procurement.goods_receipt_lines
Columnas: id; goods_receipt_id; purchase_order_line_id; product_id; lot_id nullable; quantity_received; unit_cost_snapshot; promised_lead_snapshot nullable; actual_lead_days nullable; line_no; metadata.
Constraints: qty>0; cost>=0; lead>=0; unique(receipt,line_no).


procurement.supplier_incident_types
Columnas: id; code; name; default_impact; active; created/updated.
Constraints: code unique; impact LOW/MEDIUM/HIGH/CRITICAL/POSITIVE.


procurement.supplier_incidents
Columnas: id; supplier_id; supplier_product_id nullable; type_id; purchase_order_id nullable; goods_receipt_id nullable; product_id nullable; severity; impact; status; incident_at; resolved_at nullable; closed_at nullable; description; resolution; evidence_file_id nullable; created/updated.
Constraints: status OPEN/IN_PROGRESS/RESOLVED/CANCELLED; dates>=incident; description no vacío.


procurement.supplier_warranty_cases
Columnas: id; supplier_id; supplier_product_id nullable; product_id; serial_id nullable; source_after_sales_case_id nullable; status; opened_at; supplier_response_days_snapshot nullable; resolved_at/closed_at nullable; resolution_type; notes; created/updated.
Constraints: status OPEN/PENDING_SUPPLIER/IN_REVIEW/RESOLVED/REJECTED/CANCELLED; dates válidas.


procurement.supplier_warranty_events
Columnas: id; supplier_warranty_case_id; event_type; occurred_at; actor_id nullable; details; evidence_file_id nullable.
Constraints: append-only.


procurement.supplier_performance_snapshots
Columnas: id; supplier_id; supplier_product_id nullable; product_id nullable; period_start/end; on_time_rate; fill_rate; defect_rate; lead_score; warranty_score; incident_score; adjusted_score; confidence_pct; supplier_rank nullable; evidence_count; model_version; created_at/by.
Constraints: period valid; rates0..1; scores0..100; immutable; unique(supplier_product,period).


procurement.consignment_contracts
Columnas: id; supplier_id; contract_code; status; effective_from/to; settlement_frequency; currency_code; document_file_id nullable; terms_snapshot jsonb; created/updated.
Constraints: dates; frequency WEEKLY/BIWEEKLY/MONTHLY/ON_DEMAND; status DRAFT/ACTIVE/SUSPENDED/CLOSED; unique(supplier,contract_code).


procurement.consignment_settlement_items
Columnas: id; consignment_contract_id; supplier_id; product_id; serial_id nullable; source_sales_order_id; source_invoice_id nullable; sold_at; contractual_unit_cost; currency_code; finance_payable_ref nullable; status; created_at.
Constraints: cost>=0; status PENDING_FINANCE/POSTED_TO_FINANCE/CANCELLED/REVERSED; unique(contract,serial,source_sales_order) cuando serial; append-oriented. No campo de “paid amount” autoritativo.


3. BP


bp.profiles
Columnas: id; business_unit_id; code; name; status; current_profile_version_id nullable; created/updated.
Constraints: ACTIVE/INACTIVE/RETIRED; unique(business_unit_id,code).


bp.profile_versions
Columnas: id; profile_id; version_no; status; opening_pct; closing_pct; rounding_mode; rounding_increment; valid_from/to; rules_json; published_at/by; created_at/by.
Constraints: opening/closing 0..1; opening>=closing; increment>0; valid dates; unique(profile,version); PUBLISHED immutable.


bp.product_assignments
Columnas: id; product_id; profile_id; profile_version_id; cost_version_id; cost_snapshot; status; valid_from/to; assigned_by; created/updated.
Constraints: cost>=0; status NEW/TESTING/EVALUATING/VALIDATED/REQUIRES_ADJUSTMENT/DISCONTINUED; valid dates; una asignación vigente por product mediante partial unique/exclusion según fechas.


bp.price_levels
Columnas: id; product_assignment_id; profile_version_id; price_level; percentage; raw_price; final_price; authority_required; created_at/by.
Constraints: level1..10; percentage0..1; prices>=0; authority NONE para1-5, LIDER6-8, GERENCIA9-10 baseline; unique(assignment,level); immutable.


bp.price_authorizations
Columnas: id; business_unit_id; product_assignment_id; price_level_id; seller_profile_id nullable; operation_type; operation_ref; requested_price; final_price; required_permission_code; status; requested_at/by; decided_at/by nullable; expires_at nullable; used_at nullable; idempotency_key; reason.
Constraints: level6..10; requested/final>=0; status REQUESTED/APPROVED/REJECTED/EXPIRED/USED/CANCELLED; unique(business_unit,idempotency_key); unique(operation,assignment,level); USED solo desde APPROVED; no precio inferior al nivel BP autorizado.


bp.model_cycles / recommendations / cost_simulations / sales_tracking / supplier_analysis
Se mantienen con las métricas AS-IS avanzadas. Todos los valores monetarios no negativos; scores/rates acotados; snapshots finales inmutables; refs a Product/Supplier/Seller; índices por product/period/status. No se consideran ledgers ni SoR de Sales/Procurement.


4. COMMERCIAL


commercial.seller_profiles
Columnas: id; employee_id; user_id; business_unit_id; seller_code; status; primary_team_ref nullable; started_at; ended_at nullable; created/updated.
Constraints: ACTIVE/INACTIVE/SUSPENDED; ended>=started; unique(business_unit_id,seller_code); un profile activo por employee+business unit.


commercial.goals
Columnas: id; business_unit_id; goal_scope; employee_id nullable; team_ref nullable; goal_type; period_start/end; target_amount nullable; target_units nullable; currency_code nullable; status; created_by; created/updated.
Constraints: scope EMPLOYEE/TEAM/BUSINESS_UNIT; exactamente target scope correspondiente; target presente; period valid; DRAFT/ACTIVE/CLOSED/CANCELLED.


commercial.commercial_calendar
Columnas: id; business_unit_id; location_id nullable; event_date; event_type; name; target_multiplier; active; metadata.
Constraints: multiplier>=0; name/type no vacíos.


commercial.production_events
Columnas: id; business_unit_id; seller_profile_id; employee_id; metric_type; quantity nullable; amount nullable; currency_code nullable; source_domain; source_entity_type; source_entity_id; occurred_at; status; reversal_of nullable; created_at/by.
Constraints: quantity o amount presente; status POSTED/REVERSED/VOID; REVERSED requiere reversal_of; append-only.


commercial.incentive_rules
Columnas: id; business_unit_id; code; version_no; status; valid_from/to; calculation_basis; rule_definition jsonb; approved_by; published_at; created_at/by.
Constraints: unique(code,version); PUBLISHED immutable.


commercial.incentive_calculations
Columnas: id; incentive_rule_id; seller_profile_id; period_start/end; source_metric_snapshot jsonb; calculated_amount; currency_code; status; payroll_reference nullable; created_at/by.
Constraints: amount>=0; status CALCULATED/APPROVED/SENT_TO_PAYROLL/CANCELLED; snapshot immutable después APPROVED.


5. SALES


sales.quotations
Columnas: id; business_unit_id; party_id; customer_profile_id nullable; opportunity_id nullable; seller_profile_id; quotation_number; status; current_version_id nullable; created_at/by; updated_at/by; cancelled_at/by nullable; cancel_reason; version_no.
Constraints: status ACTIVE/CANCELLED/CONVERTED; unique(business_unit_id,quotation_number); no totales autoritativos aquí.
Índices: party_id,status; seller_profile_id,status; opportunity_id.


sales.quotation_versions
Columnas: id; quotation_id; version_no; status; currency_code; commercial_mode; subtotal; discount_amount; tax_amount; total; terms_snapshot jsonb; fiscal_request_snapshot jsonb nullable; layaway_terms_snapshot jsonb nullable; external_financing_snapshot jsonb nullable; logistics_quote_ref nullable; issued_at/by nullable; supersedes_version_id nullable; created_at/by.
Constraints: totals>=0; unique(quotation,version); status DRAFT/ISSUED/SUPERSEDED/CANCELLED; ISSUED immutable; supersedes debe ser misma quotation; no expiración automática obligatoria.


sales.quotation_version_lines
Columnas: id; quotation_version_id; line_no; line_type; product_id nullable; description_snapshot; quantity; warehouse_id nullable; cost_version_id nullable; cost_snapshot; bp_assignment_id nullable; bp_profile_version_id nullable; price_level_id nullable; bp_authorization_id nullable; mathematical_price_snapshot nullable; unit_price; discount_amount; tax_rate_snapshot; tax_amount; subtotal; total; service_code nullable; metadata.
Constraints: line_type PRODUCT/SERVICE; PRODUCT requiere product; SERVICE puede no tener product/warehouse; qty>0; montos>=0; unique(version,line_no); immutable cuando version ISSUED.


sales.sales_orders
Columnas: id; business_unit_id; legal_entity_id; party_id; customer_profile_id nullable; accepted_quotation_version_id nullable; seller_profile_id; order_number; commercial_mode; status; currency_code; subtotal; discount_amount; tax_amount; total; inventory_reservation_id nullable; reservation_expires_at nullable; credit_application_ref nullable; external_financing_request_id nullable; layaway_contract_id nullable; idempotency_key; created/updated; processed_at/by nullable; cancelled_at/by nullable; cancel_reason; version_no.
Constraints: totals>=0; mode CASH/LAYAWAY/EXTERNAL_FINANCING/CP_CREDIT/COD; unique(business_unit,order_number); unique(business_unit,idempotency_key); if from quote accepted_version required; terminal states no reopening without explicit command/version.


sales.sales_order_lines
Columnas: id; sales_order_id; line_no; source_quotation_version_line_id nullable; line_type; product_id nullable; description_snapshot; quantity; warehouse_id nullable; cost_snapshot; BP snapshots/refs; unit_price; discount/tax/subtotal/total; reservation_line_id nullable; fulfillment_status; metadata.
Constraints: qty>0; amounts>=0; unique(order,line_no); references exact source version line when quote-based.


sales.layaway_contracts
Columnas: id; sales_order_id; party_id; inventory_reservation_id; contract_number; status; currency_code; price_total; initial_pct; initial_amount; financed_principal; term_months; monthly_interest_pct; monthly_interest_amount; scheduled_interest; scheduled_total; installment_amount; grace_days; legal_review_version nullable; activated_at; completed_at nullable; cancelled_at nullable; version_no; created_at/by.
Constraints: nonnegative financials; term>0; initial<=total; status DRAFT/ACTIVE/COMPLETED/CANCELLED/DEFAULTED; interés productivo requiere policy/legal gate habilitado; unique(contract_number scope).


sales.layaway_schedule
Columnas: id; layaway_contract_id; installment_no; due_date; principal_amount; interest_amount; total_amount; status; paid_amount_projection; billing_invoice_ref nullable.
Constraints: amounts>=0; unique(contract,installment_no); status SCHEDULED/PARTIALLY_PAID/PAID/CANCELLED. Es schedule comercial, no Credit installment.


sales.external_financing_requests
Columnas: id; sales_order_id; provider_connection_id; external_request_id nullable; status; requested_amount; currency_code; requested_at; decided_at nullable; decision_code nullable; approved_amount nullable; external_payload_ref protected; idempotency_key; created_at/by.
Constraints: amounts>=0; status DRAFT/SUBMITTED/PENDING/APPROVED/REJECTED/CANCELLED/ERROR; unique(provider_connection,external_request_id) cuando presente; unique(idempotency scope).


sales.fulfillments
Columnas: id; sales_order_id; fulfillment_number; fulfillment_type; status; warehouse_id nullable; logistics_operation_ref nullable; requested_at; ready_at nullable; confirmed_at/by nullable; cancelled_at nullable; inventory_movement_id nullable; idempotency_key; created/updated.
Constraints: type PICKUP/INTERNAL_DELIVERY/MBX/EXTERNAL_CARRIER; status REQUESTED/RESERVED/READY/DISPATCHED/COMPLETED/CANCELLED; DISPATCHED/COMPLETED que mueve stock requiere movement; unique(order,fulfillment_number); unique(idempotency).


sales.fulfillment_lines
Columnas: id; fulfillment_id; sales_order_line_id; product_id; warehouse_id; quantity; reservation_line_id nullable; serial_id nullable; lot_id nullable; inventory_movement_line_id nullable; status.
Constraints: qty>0; serial=>qty=1; total fulfilled no excede order line; unique(fulfillment,line/orderline/serial conforme caso).


6. BILLING


billing.fiscal_document_types
Columnas: id; legal_entity_id; code; name; tax_rate_default nullable; electronic; status; valid_from/to; configuration jsonb; version_no; created/updated.
Constraints: rates>=0; valid dates; unique(legal_entity_id,code,version_no). Productive config pending DGII.


billing.fiscal_sequences
Columnas: id; legal_entity_id; fiscal_document_type_id; series/prefix; next_number; start_number; end_number nullable; valid_from/to; status; external_authorization_ref nullable; version_no; created/updated.
Constraints: numbers positive; next within range; unique(entity,type,series,version); mutation only serialized server-side; no general Platform sequence.


billing.fiscal_authorizations
Columnas: id; legal_entity_id; fiscal_document_type_id; party_id; sales_order_id nullable; requested_amount; tax_rate_snapshot; status; token_hash nullable; requested_at/by; decided_at/by nullable; expires_at; consumed_at/by nullable; reason; version_no.
Constraints: amount/rate>=0; status REQUESTED/AUTHORIZED/REJECTED/EXPIRED/CONSUMED/CANCELLED; expires>=requested; token never cleartext.


billing.invoices
Columnas: id; legal_entity_id; business_unit_id; sales_order_id; party_id; seller_profile_id; invoice_number; fiscal_document_type_id nullable; fiscal_sequence_id nullable; fiscal_authorization_id nullable; fiscal_external_ref nullable; status; currency_code; subtotal; discount_amount; tax_amount; total; issued_at; issued_by; voided_at/by nullable; void_reason nullable; idempotency_key; created_at; version_no.
Constraints: invoice nace de Sales Order; amounts>=0; status ISSUED/VOIDED; unique(legal_entity_id,invoice_number); unique(idempotency scope); ISSUED content immutable.
Índices: sales_order_id; party_id,issued_at; status; fiscal_external_ref.


billing.invoice_lines
Columnas: id; invoice_id; line_no; sales_order_line_id; line_type; product_id nullable; description_snapshot; quantity; cost_snapshot nullable; BP snapshots; warehouse_snapshot nullable; unit_price; discount_amount; tax_rate_snapshot; tax_amount; subtotal; total.
Constraints: qty>0; amounts>=0; unique(invoice,line_no); immutable.


billing.invoice_serial_links
Columnas: id; invoice_line_id; serial_id; sales_fulfillment_line_id nullable; linked_at; linked_by nullable.
Constraints: append-only; unique(invoice_line,serial). No altera contenido fiscal de la línea.


billing.adjustment_documents
Columnas: id; legal_entity_id; original_invoice_id; adjustment_type; adjustment_number; status; reason; subtotal_delta; tax_delta; total_delta; fiscal_external_ref nullable; requested_by; approved_by nullable; issued_at nullable; idempotency_key; created_at.
Constraints: type CREDIT_NOTE/DEBIT_NOTE/VOID_REVERSAL/OTHER_APPROVED; status REQUESTED/APPROVED/ISSUED/REJECTED/CANCELLED; approved/issued require SoD según policy; unique(idempotency).


billing.payments
Columnas: id; legal_entity_id; business_unit_id; party_id; payment_number; currency_code; amount; status; received_at/by; verified_at/by nullable; rejected_at/by nullable; evidence_file_id nullable; source_channel; idempotency_key; created_at; version_no.
Constraints: amount>0; status RECEIVED/VERIFIED/REJECTED/REVERSED; VERIFIED requiere verified fields; unique(payment_number scope); unique(idempotency); no UPDATE financiero después VERIFIED salvo state transition controlada/reversal.


billing.payment_tenders
Columnas: id; payment_id; line_no; method; amount; external_reference nullable; financial_account_hint nullable; evidence_file_id nullable; status; metadata.
Constraints: method CASH/BANK_TRANSFER/CARD/DEPOSIT/CHECK/COD/EXTERNAL_FINANCING/OTHER_APPROVED; amount>0; sum tenders=payment.amount antes VERIFIED; unique(payment,line_no); external reference unique por provider/account cuando aplique.


billing.payment_applications
Columnas: id; payment_id; invoice_id; amount_applied; applied_at; applied_by; reversed_by_application_id nullable; status; idempotency_key nullable.
Constraints: amount>0; status APPLIED/REVERSED; suma de aplicaciones activas<=monto VERIFIED; no aplicar payment no VERIFIED; no exceder saldo invoice; append-only correction.


billing.payment_reversals
Columnas: id; payment_id; reason; requested_by; approved_by; reversed_at; replacement_payment_id nullable; created_at.
Constraints: one active reversal per payment; requested_by != approved_by cuando SoD policy; payment debe VERIFIED; append-only.


7. AFTER_SALES


after_sales.warranty_cases
Columnas: id; business_unit_id; party_id; invoice_id; invoice_line_id; product_id; serial_id nullable; case_number; status; opened_at/by; issue_description; warranty_snapshot jsonb; resolution_type nullable; resolved_at/by nullable; closed_at nullable; assigned_user_id nullable; version_no; created/updated.
Constraints: status OPEN/DIAGNOSIS/PENDING_APPROVAL/PENDING_SUPPLIER/APPROVED/RESOLVED/REJECTED/CANCELLED/CLOSED; serial debe corresponder al producto/invoice cuando presente; unique(case_number scope).


after_sales.return_cases
Columnas: id; business_unit_id; party_id; invoice_id; case_number; status; return_reason; opened_at/by; approved_at/by nullable; received_at nullable; completed_at nullable; adjustment_document_id nullable; inventory_movement_id nullable; version_no; created/updated.
Constraints: status REQUESTED/UNDER_REVIEW/APPROVED/REJECTED/RECEIVED/COMPLETED/CANCELLED; approved requiere authorized actor; completed consequences deben estar reconciliadas.


after_sales.return_lines
Columnas: id; return_case_id; invoice_line_id; product_id; serial_id nullable; quantity; disposition; warehouse_id nullable; inventory_movement_line_id nullable; replacement_fulfillment_line_id nullable.
Constraints: qty>0 y <= facturado neto de devoluciones previas; disposition RETURN_TO_STOCK/QUARANTINE/DAMAGED/SCRAP/REPLACE; serial=>qty=1.


after_sales.case_events
Columnas: id; warranty_case_id nullable; return_case_id nullable; event_type; occurred_at; actor_user_id nullable; details; evidence_file_id nullable; source_domain nullable; source_entity_id nullable.
Constraints: exactamente uno de warranty/return; append-only.


after_sales.supplier_recovery_links
Columnas: id; warranty_case_id; supplier_warranty_case_id; recovery_type; status; amount_expected nullable; currency_code nullable; created_at.
Constraints: status REQUESTED/IN_PROGRESS/RECOVERED/REJECTED/CANCELLED; amount>=0; Finance reconoce cualquier recuperación monetaria real.


8. PROYECCIONES / VISTAS API PREVISTAS
No son SoR:
• api.inventory_availability
• api.product_catalog
• api.my_sales_quotes
• api.my_sales_orders
• api.cashier_pending_orders
• api.billing_invoice_balances
• api.procurement_open_orders
• api.after_sales_open_cases
• api.customer_purchase_history
Las vistas deben respetar IAM scope y Party access; no exponen costo/BP interno a cliente salvo contrato explícito.


9. VALIDACIONES QUE NO CABEN EN CHECK SIMPLE
Se implementan en application services/functions transaccionales:
• impedir stock negativo bajo concurrencia;
• reservar atomically con SELECT FOR UPDATE/advisory pattern adecuado;
• impedir solape activo de serial reservations;
• validar product_type contra operaciones físicas;
• aprobación PO según política y SoD;
• consumo single-use de BP authorization;
• recalcular/revalidar quote antes de Sales Order;
• total de fulfillment <= order qty;
• sum(tenders)=payment amount;
• sum(applications)<=verified amount y saldo invoice;
• transición de estados;
• fiscal sequence serializada;
• devolución <= venta neta;
• supplier/customer Party canonical resolution.


10. DATOS LEGACY QUE NO SE LLEVAN COMO TARGET ACTIVO
• sales.customers;
• bp.price_exceptions operativa;
• procurement.credit_payments;
• procurement.credit_obligations como ledger;
• nombres customer “purchase order”;
• invoice/payment ownership dentro de sales.
Se preservan como evidencia/versiones legacy cuando corresponda, no como business tables productivas.