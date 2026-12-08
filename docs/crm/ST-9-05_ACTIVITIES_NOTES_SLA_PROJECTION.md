# ST-9-05 — Activities / Notes / SLA Projection

Status: **COMPLETADA / PASS EN DEV**

Checkpoint: **CP-CRM-9-05**

## Scope

Canonical sources: `14_FASE_2H`, `14A_DICCIONARIO_FISICO_CRM_COMMUNICATIONS_BOT`, `14B_CONTRATOS_CRM_WHATSAPP_CHATBOT`.

This unit materializes exactly five private CRM tables:
- `crm.activity_types`
- `crm.activities`
- `crm.notes`
- `crm.sla_policy_versions`
- `crm.opportunity_sla_state`

No ST-9-06+ tables, API commands, IAM seeds, Meta configuration, provider secrets, worker automation, STAGING or PRODUCTION changes are included.

## Technical certification

Technical certified SHA: `8697091592938ebf5297fdca84f0385e2b484229`.

Same-SHA gates — **8/8 SUCCESS**:
- `ci` — `40408883277`
- `security` — `40408883459`
- `db-validate` — `40408883392`
- `st-9-01-crm-catalogs` — `40408883387`
- `st-9-02-crm-pipelines` — `40408883243`
- `st-9-03-crm-prospect-opportunities` — `40408888217`
- `st-9-04-crm-assignment` — `40408888236`
- `st-9-05-crm-activities-sla` — `40408888278`

Repository migration SoT: `20261026220000_170_crm_activities_notes_sla_projection.sql`.

Supabase DEV live migration: `20261026214549_170_crm_activities_notes_sla_projection`.

## Live DEV certification

After `_170`:
- CRM = **23 tables / 23/23 RLS**.
- Direct CRM table grants to `anon` / `authenticated` = **0**.
- Rows in all five new tables = **0**.
- `crm.activities` has an explicit ordinary-delete guard; activity history is append-oriented.
- `crm.notes` requires Party and/or Opportunity context, preserves `supersedes_note_id`, and restricts visibility to `OWNER`, `TEAM`, `MANAGEMENT`, `DOMAIN_INTERNAL`.
- SLA timing values are constrained nonnegative when present, but **no SLA threshold values are seeded or hardcoded**.
- `crm.opportunity_sla_state` remains a projection over canonical CRM/Tasks state: `next_action_task_id` references `tasks.tasks`; Tasks remains the only editable next-action SoR.
- `app_api` has no INSERT/UPDATE/DELETE/TRUNCATE privilege on `crm.opportunity_sla_state`; `app_worker` has SELECT/INSERT/UPDATE for projection maintenance.
- ST-9-06 future-scope tables remain absent.

The unit does **not** claim SLA worker/full acceptance. Runtime SLA evaluation, idempotent reminder/escalation creation and T2H-024 remain later ST-9-15/final-acceptance work.

## Governance correction discovered during precheck

Supabase migration history revalidation established the authoritative ST-9-04 live migration as:

`20261026204945_169_crm_assignment_pools_policies_runs_affinity`

This supersedes the prior documentary timestamp `20261026215444_169...`. ST-9-04 repository migration, technical certified SHA, schema content and acceptance evidence are unchanged.

## Security / performance

Security Advisor after `_170` reports INFO `rls_enabled_no_policy` for private server-side tables; this is not represented as advisor-clean. No ST-9-05-specific WARN/ERROR security blocker was identified.

Performance remains open under `INC-PERF-001`; no performance-green claim is made. `INC-GITHUB-GOV-001` remains open for the Production governance gate.

## Ownership preserved

Customer remains Party/contact master. CRM owns activity/history/SLA projection only. Tasks remains the editable next-action/reminder/escalation SoR. Communications owns message/conversation transport. People owns workforce availability; Commercial owns seller profile; Sales owns quotation/order; Billing/Finance own invoice/payment/money/ledger; Logistics owns delivery.

No ADR is required because no SoR, IAM, ledger, topology or transversal architecture decision changed.

## Next gate

`ST-9-06 — Attribution / Future Needs / Recovery` remains **PENDIENTE / NO INICIADA** and requires separate explicit approval.
