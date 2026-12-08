# ST-9-02 — Pipeline Definitions / Versions / Stages / Transitions

Status: **COMPLETADA / PASS EN DEV**

Checkpoint: **CP-CRM-9-02**

## Scope

Materializa exclusivamente la configuración versionada del pipeline CRM:
- `crm.pipeline_definitions`
- `crm.pipeline_versions`
- `crm.pipeline_stages`
- `crm.stage_transitions`

No materializa prospects, opportunities, assignments, activities, attribution, API commands, permissions/seeds ni integraciones de bloques posteriores.

## Technical certification

Technical certified SHA: `007b144c37edf79969c2ab6965f363f564dd7ebc`.

Same-SHA gates:
- `ci` — `40390675313` — SUCCESS
- `security` — `40390675520` — SUCCESS
- `db-validate` — `40390675368` — SUCCESS
- `st-9-01-crm-catalogs` — `40390675280` — SUCCESS
- `st-9-02-crm-pipelines` — `40390675282` — SUCCESS

The ST-9-02 workflow rebuilt from zero, applied `_167`, ran db lint, ST-9-01 regression, ST-9-02 structural and behavioral suites, and global SECURITY DEFINER assertions.

Behavioral coverage includes:
- business-unit scoped pipeline code uniqueness;
- positive immutable version numbering;
- one current `PUBLISHED` version per pipeline;
- stage code and position uniqueness within a version;
- rejection of self transitions;
- rejection of transitions crossing pipeline versions;
- published/retired configuration immutability;
- controlled `PUBLISHED -> RETIRED` transition;
- local CI actor provisioning through canonical Auth -> IAM mirroring inside a transaction and full rollback.

## Repository migration

`supabase/migrations/20261026193500_167_crm_pipeline_definitions_versions_stages_transitions.sql`

## Supabase DEV

Live migration: `20261026195858_167_crm_pipeline_definitions_versions_stages_transitions`.

Certified live result:
- CRM = **7 tables / 7/7 RLS**.
- New tables: `pipeline_definitions`, `pipeline_versions`, `pipeline_stages`, `stage_transitions`.
- Existing ST-9-01 catalogs preserved: `sources`, `tags`, `loss_reasons`.
- Direct table grants to `anon` / `authenticated`: **0**.
- Pipeline configuration rows: **0**; no fake live fixtures or seeds.
- Cross-version composite FK guards present: **2**.
- Pipeline immutability triggers present: **3**.
- Future ST-9-03 tables (`prospects`, `opportunities`, `opportunity_stage_history`, `opportunity_interests`): **0**.

Security Advisor after DDL reports only INFO `rls_enabled_no_policy`, including CRM private tables. This is consistent with the current private server-side boundary and zero browser grants; it is not claimed as a clean/no-advisory state. Performance remains tracked by `INC-PERF-001` and is not declared green.

## Governance constraints preserved

- CRM does not duplicate Customer/Party, Sales, Tasks, Communications, Billing, Finance or Logistics ownership.
- Browser access remains blocked from raw CRM tables.
- No Meta/WhatsApp setup or production provider secrets were created.
- PR #9 remains OPEN / DRAFT / NO MERGE.
- STAGING and PRODUCTION were not touched.

## Next gate

`ST-9-03 — Prospect / Opportunity / History / Interests` remains **PENDING / NOT STARTED** and requires separate explicit approval.
