# PH-9 — CRM / Communications / WhatsApp / Chatbot

Status: **ACTIVE / DEV ONLY — 6/15 = 40.0%**

Current checkpoint: **CP-CRM-9-06**

Base: FASE 8 / CP-CREDIT-8-12 cerrada en DEV. Esta fase reutiliza Foundation, Customer, IAM, People, Commercial, Sales, Tasks, Communications, Audit y Events. No duplica Customer, Product, Sales, Billing, Finance, Logistics, Tasks ni Messages.

## Baseline canónico

- `14_FASE_2H — DISENO_FISICO_CRM_COMMERCIAL_ENGAGEMENT_WHATSAPP_CHATBOT_CYPMBX`
- `14A_DICCIONARIO_FISICO_CRM_COMMUNICATIONS_BOT — COLUMNAS_CONSTRAINTS_INDICES`
- `14B_CONTRATOS_CRM_WHATSAPP_CHATBOT — ESTADOS_COMANDOS_EVENTOS_IDEMPOTENCIA`

Ownership congelado:
- Customer = Party/contact master.
- CRM = prospect context, opportunity, pipeline, assignment, activities, attribution, future needs, recovery/post-sale commercial context.
- Communications = channels/accounts/conversations/messages/webhooks/templates/bot transport and engine.
- Tasks = editable next action, reminders and escalations.
- People = workforce availability source.
- Commercial = seller profile and commercial production.
- Sales = quotations/orders.
- Billing/Finance = invoices/payments/money/ledger.
- Logistics = delivery operations.
- Audit/Events = traceability and decoupling.

Schemas `crm` and `communications` remain private. Browser access is only through curated `api` surfaces; no direct browser DML on internal tables. Realtime is Private Broadcast only. Provider secrets remain server-side/Secret Manager and never in DB plaintext/frontend/Git/Drive.

## Implementation sequence

Each unit requires separate explicit approval.

1. **ST-9-01 — CRM Catalogs / Sources / Tags / Loss Reasons — COMPLETADA / PASS**
2. **ST-9-02 — Pipeline Definitions / Versions / Stages / Transitions — COMPLETADA / PASS**
3. **ST-9-03 — Prospect / Opportunity / History / Interests — COMPLETADA / PASS**
4. **ST-9-04 — Assignment Pools / Policies / Runs / Seller Affinity — COMPLETADA / PASS**
5. **ST-9-05 — Activities / Notes / SLA Projection — COMPLETADA / PASS**
6. **ST-9-06 — Attribution / Future Needs / Recovery — COMPLETADA / PASS**
7. **ST-9-07 — Communications Attachments / Entity Links / Locations — PENDIENTE / NO INICIADA**
8. **ST-9-08 — Bot Flow / Version / Nodes / Edges / Publication**
9. **ST-9-09 — Bot Sessions / Events / Actions / Handoffs**
10. **ST-9-10 — Message Templates / Automation**
11. **ST-9-11 — Sales Source-Reference Integration**
12. **ST-9-12 — API Commands / Curated Views**
13. **ST-9-13 — IAM Permissions / Technical Seeds**
14. **ST-9-14 — RLS / Grants / Private Broadcast**
15. **ST-9-15 — Workers / Integrations / Observability / Full Acceptance**

Full phase acceptance: **T2H-001..T2H-026**.

## Certified checkpoints

### ST-9-01
Technical SHA `e7279bcff1d65788e507d561078b5266067a2000`. Gates: ci `40384526984`, security `40384526964`, db-validate `40384527018`, ST-9-01 `40384527079`, all SUCCESS. Repo migration `20261026191500_166_crm_catalogs_sources_tags_loss_reasons.sql`; DEV live `20261026191722_166_crm_catalogs_sources_tags_loss_reasons`. Closure: CRM 3/3 RLS, 0 browser grants, 0 seeds. Detailed evidence: `docs/crm/ST-9-01_CATALOGS_SOURCES_TAGS_LOSS_REASONS.md`.

### ST-9-02
Technical SHA `007b144c37edf79969c2ab6965f363f564dd7ebc`. Gates: ci `40390675313`, security `40390675520`, db-validate `40390675368`, ST-9-01 `40390675280`, ST-9-02 `40390675282`, all SUCCESS. Repo migration `20261026193500_167_crm_pipeline_definitions_versions_stages_transitions.sql`; DEV live `20261026195858_167_crm_pipeline_definitions_versions_stages_transitions`. Closure: CRM 7/7 RLS, 0 browser grants, version/cross-version guards certified. Detailed evidence: `docs/crm/ST-9-02_PIPELINE_DEFINITIONS_VERSIONS_STAGES_TRANSITIONS.md`.

### ST-9-03
Technical SHA `a172ff91763ad53886854eafcd02276f59802fa7`. Gates: ci `40394781182`, security `40394781289`, db-validate `40394781243`, ST-9-01 `40394781277`, ST-9-02 `40394781250`, ST-9-03 `40394781344`, all SUCCESS. Repo migration `20261026202000_168_crm_prospect_opportunity_history_interests.sql`; authoritative DEV live `20261026202616_168_crm_prospect_opportunity_history_interests`. Closure: CRM 11/11 RLS, 0 browser grants, 4 new tables 0 rows, stage/history guards certified. Detailed evidence: `docs/crm/ST-9-03_PROSPECT_OPPORTUNITY_HISTORY_INTERESTS.md`.

### ST-9-04
Technical SHA `eec06138379dee0b8d58e9dcf2621956b7dd4449`. Gates: ci `40398387034`, security `40398387049`, db-validate `40398387083`, ST-9-01 `40398387021`, ST-9-02 `40398386979`, ST-9-03 `40398387121`, ST-9-04 `40398387024`, all SUCCESS. Repo migration `20261026204500_169_crm_assignment_pools_policies_runs_affinity.sql`. Authoritative DEV live `20261026204945_169_crm_assignment_pools_policies_runs_affinity`; prior documentary timestamp `20261026215444_169...` is superseded without changing technical content. Closure: CRM 18/18 RLS, 0 browser grants, 7 new tables 0 rows, current-assignment FK, one-active-assignment uniqueness and run idempotency certified. Detailed evidence: `docs/crm/ST-9-04_ASSIGNMENT_POOLS_POLICIES_RUNS_AFFINITY.md`.

### ST-9-05
Technical SHA `8697091592938ebf5297fdca84f0385e2b484229`. Same-SHA gates 8/8 SUCCESS: ci `40408883277`, security `40408883459`, db-validate `40408883392`, ST-9-01 `40408883387`, ST-9-02 `40408883243`, ST-9-03 `40408888217`, ST-9-04 `40408888236`, ST-9-05 `40408888278`. Repo migration `20261026220000_170_crm_activities_notes_sla_projection.sql`.

**Governance correction revalidated during ST-9-06:** authoritative DEV live `_170` is `20261026220411_170_crm_activities_notes_sla_projection`, superseding the prior documentary timestamp `20261026214549_170...`. ST-9-05 technical SHA/content/acceptance are unchanged.

Closure: CRM 23/23 RLS at ST-9-05, 0 browser grants, five new tables 0 rows; activities delete guard, note supersession/visibility and Tasks-backed SLA projection certified. No SLA business thresholds were seeded. Detailed evidence: `docs/crm/ST-9-05_ACTIVITIES_NOTES_SLA_PROJECTION.md`.

### ST-9-06
Technical certified SHA: `5cede84061f3705cf210616aabe97b19216b10a9`.

Same-SHA gates — **9/9 SUCCESS**:
- `ci` — `40412294027`
- `security` — `40412293760`
- `db-validate` — `40412293840`
- `st-9-01-crm-catalogs` — `40412294256`
- `st-9-02-crm-pipelines` — `40412293930`
- `st-9-03-crm-prospect-opportunities` — `40412294269`
- `st-9-04-crm-assignment` — `40412294200`
- `st-9-05-crm-activities-sla` — `40412294197`
- `st-9-06-crm-attribution-recovery` — `40412293999`

Repository migration SoT: `20261026223000_171_crm_attribution_future_needs_recovery.sql`.
Supabase DEV live migration: `20261026223153_171_crm_attribution_future_needs_recovery`.

Live result after `_171`:
- CRM = **30 tables / 30/30 RLS**.
- New tables: `opportunity_closures`, `campaigns`, `attribution_touches`, `future_needs`, `post_sale_policies`, `recovery_cases`, `recovery_attempts`.
- Direct CRM table grants to `anon`/`authenticated`: **0**.
- Seven new tables contain **0 live rows**; no fake fixtures or business seeds.
- `prospect_profiles.first_campaign_id` now has its canonical FK to campaigns.
- Opportunity closure history is guarded; LOST closure requires loss reason.
- Attribution history blocks ordinary DELETE and permits missing provider campaign/ad metadata without fabrication.
- Recovery attempts are append-only and Recovery preserves original/source/recovered references.
- No post-sale 24h/7d/30d values or provider IDs were hardcoded/seeded.
- No ST-9-07 objects were materialized; `crm.opportunity_tags` and Communications attachment/entity/location extensions remain absent.

The first candidate `2a666139aa29feffd46d3d8bb0e177ae649e3eb7` was blocked before DEV by an invalid behavioral fixture (`TERMINAL_LOST` vs canonical `LOST`). No failed-candidate SQL reached DEV. Final certification and promotion use only `5cede84061f3705cf210616aabe97b19216b10a9`.

Security Advisor after `_171`: INFO `rls_enabled_no_policy` remains on private server-side tables; no advisor-clean claim and no ST-9-06-specific security blocker. Performance hardening remains open under `INC-PERF-001`; `INC-GITHUB-GOV-001` remains open for Production.

Detailed evidence: `docs/crm/ST-9-06_ATTRIBUTION_FUTURE_NEEDS_RECOVERY.md`.

## Acceptance baseline

Full phase acceptance must cover **T2H-001..T2H-026** without weakening prior-domain guarantees. T2H-025/T2H-026 have their structural persistence baseline in ST-9-06; full API/event/worker/end-to-end acceptance remains later scope.

## External gates

Do not invent during DEV:
- official Meta/WhatsApp Business Platform setup and verification;
- real WABA / phone-number identifiers;
- provider secrets/configuration;
- final SLA/capacity/post-sale timing values not explicitly approved.

## Activation evidence

At PH-9 activation: Git base `feat/8-credit-lending-collections` @ `f8959e82bd9e03edea6da2c915c8931d64ac64d8`; Supabase DEV ended at `_165`; `crm` was absent/0 tables; `communications` was 9/9 RLS with 0 browser table grants. Activation itself applied no CRM DDL/DML.

## Next gate

**ST-9-07 — Communications Attachments / Entity Links / Locations is PENDIENTE / NO INICIADA.** Do not implement ST-9-07, connect Meta, create provider secrets, touch STAGING/PRODUCTION, or merge PR #9 without separate explicit approval.
