# ST-9-01 — CRM Catalogs / Sources / Tags / Loss Reasons

Status: **COMPLETADA / PASS EN DEV**

Checkpoint: **CP-CRM-9-01**

## Scope

This unit creates the private `crm` schema foundation and only the canonical catalogs that belong to ST-9-01:

- `crm.sources`
- `crm.tags`
- `crm.loss_reasons`

The following remain intentionally deferred by the frozen PH-9 sequence:

- pipeline definitions/versions/stages/transitions → ST-9-02
- opportunities/prospect context → ST-9-03
- activities/activity types → ST-9-05
- campaigns/attribution → ST-9-06
- IAM permissions and technical seeds → ST-9-13
- final RLS/grants/Private Broadcast hardening → ST-9-14

No Meta/WhatsApp provider configuration, WABA/phone IDs, provider secrets, STAGING or PRODUCTION are part of this unit.

## GitHub certification

Technical certified SHA:

`e7279bcff1d65788e507d561078b5266067a2000`

Same-SHA gates:

- `ci` — run `40384526984` — SUCCESS
- `security` — run `40384526964` — SUCCESS
- `db-validate` — run `40384527018` — SUCCESS
- `st-9-01-crm-catalogs` — run `40384527079` — SUCCESS

The dedicated ST-9-01 workflow rebuilt local Supabase from migrations/seeds, ran DB lint, structural assertions, behavioral assertions and the global SECURITY DEFINER verifier.

Canonical repository migration:

`supabase/migrations/20261026191500_166_crm_catalogs_sources_tags_loss_reasons.sql`

Supporting artifacts:

- `scripts/db/verify_crm_catalogs.sql`
- `scripts/db/test_crm_catalogs.sql`
- `.github/workflows/st-9-01-crm-catalogs.yml`

## Supabase DEV promotion

Project: `cypmbx-dev` / `gwnnahptuxmgnrmzvodb`

Before promotion, migration history was reverified at:

`20261026174724_165_credit_read_surfaces_observability`

Only the certified ST-9-01 migration was then applied.

Live migration:

`20261026191722_166_crm_catalogs_sources_tags_loss_reasons`

The live timestamp was assigned by the Supabase connector. The repository migration remains Source of Truth; no timestamp identity is claimed.

## Live DEV certification

- CRM base tables: **3**
- CRM RLS tables: **3/3**
- Exact tables: `sources`, `tags`, `loss_reasons`
- Direct table grants to `anon`/`authenticated`: **0**
- CRM schema usage grants to `anon`/`authenticated`: **0**
- `crm.sources` rows: **0**
- `crm.tags` rows: **0**
- `crm.loss_reasons` rows: **0**
- future-scope CRM tables materialized by this block: **0**
- Communications remains **9/9 RLS** with **0** direct browser table grants

No production or business seed data was invented. Canonical permissions/seeds remain reserved for ST-9-13.

## Structural / behavioral guarantees

- `crm.sources` supports canonical global or Business Unit scoped sources.
- Source codes are case-insensitively unique within their applicable scope.
- `crm.tags` codes are case-insensitively unique per Business Unit.
- `crm.loss_reasons` codes are case-insensitively unique per Business Unit.
- `requires_explanation` is persisted on loss reasons.
- All three tables use the canonical `platform.business_units` FK where applicable.
- Browser access to internal CRM schema/tables remains blocked.
- Behavioral fixtures run transactionally and roll back.

## Advisors

Security Advisor after promotion reports only `INFO rls_enabled_no_policy`, including the three private CRM tables. This is consistent with the current private server-side boundary plus zero browser grants; no ST-9-01-specific WARN/ERROR security blocker was identified.

Performance Advisor remains not clean and is tracked under `INC-PERF-001`. Current broad DEV findings are **667** `unindexed_foreign_keys` INFO, **573** `unused_index` INFO and **18** `multiple_permissive_policies` WARN. The three new CRM lookup indexes may appear unused because DEV has no representative workload; they are not removed on that basis.

`INC-GITHUB-GOV-001` also remains OPEN for its Production gate.

## Ownership preserved

- Customer remains Party/contact master.
- CRM owns commercial engagement context and its catalogs.
- Communications remains message/conversation transport and bot infrastructure.
- Tasks remains the only editable next-action SoR.
- Sales/Billing/Finance/Logistics/People/Commercial retain their existing ownership boundaries.

No ADR is required because ST-9-01 implements the frozen 14/14A/14B baseline without changing SoR, ownership, IAM architecture, ledger or topology.

## Continuity

PH-9 progress after this unit: **1/15 = 6.7%**.

PR #9 must remain **OPEN / DRAFT / NO MERGE**.

Next unit: **ST-9-02 — Pipeline Definitions / Versions / Stages / Transitions** — PENDIENTE / NO INICIADA. It requires a separate explicit approval before implementation.
