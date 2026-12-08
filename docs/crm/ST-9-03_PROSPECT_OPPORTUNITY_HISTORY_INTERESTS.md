# ST-9-03 — Prospect / Opportunity / History / Interests

Status: **COMPLETADA / PASS EN DEV**

Checkpoint: **CP-CRM-9-03**

## Canonical scope

Sources: `14_FASE_2H`, `14A_DICCIONARIO_FISICO_CRM_COMMUNICATIONS_BOT`, `14B_CONTRATOS_CRM_WHATSAPP_CHATBOT`.

Materialized exactly four CRM tables:
- `crm.prospect_profiles`
- `crm.opportunities`
- `crm.opportunity_stage_history`
- `crm.opportunity_interests`

Deferred by canonical order: assignment/affinity ST-9-04, activities/SLA ST-9-05, attribution/campaigns/recovery ST-9-06, Sales source-reference integration ST-9-11, API commands/views ST-9-12, IAM/seeds ST-9-13 and final RLS/grants/broadcast hardening ST-9-14.

## GitHub certification

Technical certified SHA: `a172ff91763ad53886854eafcd02276f59802fa7`.

Same-SHA gates:
- `ci` — `40394781182` — SUCCESS
- `security` — `40394781289` — SUCCESS
- `db-validate` — `40394781243` — SUCCESS
- `st-9-01-crm-catalogs` — `40394781277` — SUCCESS
- `st-9-02-crm-pipelines` — `40394781250` — SUCCESS
- `st-9-03-crm-prospect-opportunities` — `40394781344` — SUCCESS

Repository migration SoT: `20261026202000_168_crm_prospect_opportunity_history_interests.sql`.

The first candidate SHA `262478503f99b11d4b1a5b7398d3a55af4616656` was blocked before DEV because the historical ST-9-01 verifier still treated `crm.opportunities` as future scope. The migration itself rebuilt successfully. The sentinel was advanced without weakening later-scope guards, producing the final certified SHA above. No DEV promotion occurred before the final 6/6 same-SHA SUCCESS state.

## Behavioral / structural acceptance

Certified on the final technical SHA:
- prospect uniqueness by `party_id + business_unit_id`;
- T2H-005 baseline: the same Party may own multiple opportunities;
- `current_stage_id` must belong to the exact `pipeline_version_id` of the opportunity;
- opportunity history is pinned to the opportunity's pipeline version and stage version;
- `opportunity_stage_history` is append-only;
- an interest requires product and/or category context;
- invalid interest types fail closed;
- transactional fixtures rollback and do not create live data;
- historical ST-9-01/ST-9-02 regressions and global SECURITY DEFINER assertions remain PASS.

Intentional deferred FKs:
- `opportunities.current_assignment_id` has no FK until ST-9-04 materializes assignments;
- `prospect_profiles.first_campaign_id` has no FK until ST-9-06 materializes campaigns.

## Supabase DEV

Project: `cypmbx-dev` / `gwnnahptuxmgnrmzvodb`.

Live migration: `20261026203859_168_crm_prospect_opportunity_history_interests`.

The connector assigned the live timestamp; it is not represented as timestamp-identical to the repository filename.

Live certification after `_168`:
- CRM base tables: **11**;
- CRM RLS: **11/11**;
- direct CRM table grants to `anon`/`authenticated`: **0**;
- `prospect_profiles`: **0 rows**;
- `opportunities`: **0 rows**;
- `opportunity_stage_history`: **0 rows**;
- `opportunity_interests`: **0 rows**;
- later-scope ST-9-04+ tables checked: **0**;
- opportunity pipeline/stage composite guard: present;
- three stage-history consistency FKs: present;
- append-only history trigger: present;
- early assignment FK: absent by design;
- early campaign FK: absent by design.

Security Advisor after DDL reports only INFO `rls_enabled_no_policy`, consistent with private/server-side schemas and zero browser grants. It is not represented as an advisory-clean state. Performance remains open under `INC-PERF-001`; `INC-GITHUB-GOV-001` remains open for the Production governance gate.

## Ownership / boundaries

Customer remains Party/contact master. CRM owns prospect/opportunity commercial context. Communications owns conversation/message/bot transport. Tasks remains the only editable next-action SoR. Commercial owns seller profile; Sales owns quotation/order; Billing/Finance own invoice/payment/money/ledger; Logistics owns delivery.

No Meta/WhatsApp connection, WABA/phone IDs, provider secrets, STAGING, PRODUCTION or legacy systems were touched.

## Next gate

PH-9 / TASK-9 advances to **3/15 = 20.0%**.

**ST-9-04 — Assignment Pools / Policies / Runs / Seller Affinity remains PENDIENTE / NO INICIADA and requires separate explicit approval.** PR #9 remains OPEN / DRAFT / NO MERGE.
