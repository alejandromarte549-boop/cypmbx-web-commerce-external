# ST-9-04 — Assignment Pools / Policies / Runs / Seller Affinity

Status: **COMPLETADA / PASS EN DEV**

Checkpoint: **CP-CRM-9-04**

## Scope implementado

ST-9-04 materializa exclusivamente la persistencia y configuración base de assignment CRM:

- `crm.assignment_pools`
- `crm.assignment_pool_members`
- `crm.assignment_policy_versions`
- `crm.assignment_runs`
- `crm.assignment_run_candidates`
- `crm.opportunity_assignments`
- `crm.party_seller_affinities`
- FK diferido `crm.opportunities.current_assignment_id -> crm.opportunity_assignments(id)`

No se implementaron todavía API/commands públicos, workers de asignación, SLA/activity, attribution/campaigns ni integración Meta/WhatsApp. Esos alcances permanecen reservados para sus ST posteriores.

## Certificación GitHub

Technical certified SHA: `eec06138379dee0b8d58e9dcf2621956b7dd4449`.

Same-SHA gates — **7/7 SUCCESS**:

- `ci` — `40398387034`
- `security` — `40398387049`
- `db-validate` — `40398387083`
- `st-9-01-crm-catalogs` — `40398387021`
- `st-9-02-crm-pipelines` — `40398386979`
- `st-9-03-crm-prospect-opportunities` — `40398387121`
- `st-9-04-crm-assignment` — `40398387024`

Repository migration:
`20261026204500_169_crm_assignment_pools_policies_runs_affinity.sql`.

## Supabase DEV

Live migration:
`20261026215444_169_crm_assignment_pools_policies_runs_affinity`.

Live certification after `_169`:

- CRM = **18 base tables / 18/18 RLS**.
- Direct CRM table grants to `anon`/`authenticated` = **0**.
- Seven new ST-9-04 tables = **0 rows each**; no fake live fixtures or seeds.
- `crm_opportunities_current_assignment_fk` present = **1**.
- `crm_opportunity_assignments_one_active_uq` present = **1**; exactly one active assignment per opportunity is enforced structurally.
- `assignment_runs.idempotency_key` is unique.
- Assignment candidate snapshots preserve evaluated seller rows and exclusion evidence.
- Assignment history is preserved by ending prior rows and inserting a new row; reassignment reason fields are retained.
- No ST-9-05+ tables were materialized: `activity_types`, `activities`, `sla_policy_versions`, `campaigns`, `attribution_touches` all remain absent.

Behavioral baseline covers the storage/invariant portions of T2H-010..T2H-013, including one active assignment, idempotent run identity, affinity persistence and reassignment history/reason. Full runtime eligibility evaluation, command authorization and worker behavior remain for later command/worker STs and final acceptance.

## Governance correction

Live migration history revalidation during ST-9-04 established that the authoritative DEV version for ST-9-03 is:

`20261026202616_168_crm_prospect_opportunity_history_interests`

This supersedes the earlier documentary timestamp `20261026203859_168...`; the ST-9-03 technical content and certified SHA are unchanged.

## Advisors / incidents

- Security Advisor: INFO `rls_enabled_no_policy` remains on private server-side tables. This is not represented as advisor-clean; direct browser grants remain zero.
- Performance Advisor continues to report hardening opportunities tracked under `INC-PERF-001`; performance is not declared green.
- `INC-GITHUB-GOV-001` remains open for the Production governance gate.

## Next gate

**ST-9-05 — Activities / Notes / SLA Projection — PENDIENTE / NO INICIADA.**

Do not start ST-9-05, connect Meta, create provider secrets, touch STAGING/PRODUCTION, or merge PR #9 without separate explicit approval.
