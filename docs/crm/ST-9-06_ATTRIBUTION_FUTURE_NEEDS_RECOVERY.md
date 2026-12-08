# ST-9-06 — Attribution / Future Needs / Recovery

Status: **COMPLETADA / PASS EN DEV**
Checkpoint: **CP-CRM-9-06**

## Canonical scope

Sources: `14_FASE_2H`, `14A_DICCIONARIO_FISICO_CRM_COMMUNICATIONS_BOT`, `14B_CONTRATOS_CRM_WHATSAPP_CHATBOT`.

ST-9-06 materializes the canonical persistence needed for attribution, future needs, post-sale commercial context and recovery without duplicating Customer, Sales, Tasks, Communications, Finance or Product ownership.

New CRM tables:
- `crm.opportunity_closures`
- `crm.campaigns`
- `crm.attribution_touches`
- `crm.future_needs`
- `crm.post_sale_policies`
- `crm.recovery_cases`
- `crm.recovery_attempts`

Deferred canonical relation promoted in this ST:
- `crm.prospect_profiles.first_campaign_id -> crm.campaigns(id)`.

`opportunity_closures` is included because `recovery_cases.source_closure_id` canonically references it and Opportunity closure history is required by the physical design. `crm.opportunity_tags` is not a dependency of this unit and remains intentionally outside ST-9-06.

## GitHub certification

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

Repository migration SoT:
`20261026223000_171_crm_attribution_future_needs_recovery.sql`.

Structural verifier: `scripts/db/verify_crm_attribution_recovery.sql`.
Behavioral suite: `scripts/db/test_crm_attribution_recovery.sql`.
Dedicated workflow: `.github/workflows/st-9-06-crm-attribution-recovery.yml`.

### Pre-DEV candidate correction

Candidate `2a666139aa29feffd46d3d8bb0e177ae649e3eb7` was blocked before DEV because the new behavioral fixture used invalid `stage_kind='TERMINAL_LOST'`. The canonical pipeline constraint permits `ACTIVE`, `WON`, `LOST`, `REACTIVATED`, `FOLLOW_UP`; the fixture was corrected to `LOST`. No SQL from the failed candidate was promoted to DEV.

A transient Git-only branch cursor mutation was also reconciled before certification. It did not touch Supabase DEV. The only promotable technical evidence is the final 9/9-green SHA `5cede84061f3705cf210616aabe97b19216b10a9`.

## Supabase DEV certification

Pre-promotion history was revalidated through authoritative `_170`:
`20261026220411_170_crm_activities_notes_sla_projection`.

This supersedes the prior documentary `_170` timestamp `20261026214549_170...`; ST-9-05 technical content/SHA/acceptance are unchanged.

Only the certified `_171` SQL was promoted. Supabase assigned live migration:
`20261026223153_171_crm_attribution_future_needs_recovery`.

Live result:
- CRM = **30 tables / 30/30 RLS**.
- Direct CRM table grants to `anon`/`authenticated` = **0**.
- All 7 ST-9-06 tables are present.
- All 7 ST-9-06 tables contain **0 live rows**; no fake fixtures or business seeds were created.
- `crm_prospect_profiles_first_campaign_fk` is present.
- `opportunity_closures` history guard is present; LOST closure requires a loss reason.
- `attribution_touches` blocks ordinary DELETE so attribution history is preserved.
- `recovery_attempts` is append-only.
- No ST-9-07 objects were materialized: `crm.opportunity_tags`, `communications.message_attachments`, `communications.message_entity_links`, `communications.message_locations` remain absent.

## Contract coverage

- Attribution accepts incomplete provider metadata. Campaign/ad identifiers remain nullable and are never fabricated, preserving the structural baseline for T2H-025.
- Recovery preserves explicit links to original opportunity, source closure and recovered opportunity/sales order, preserving the structural baseline for T2H-026.
- Post-sale timing policy remains configurable through versioned JSON; suggested 24h/7d/30d values were **not** hardcoded or seeded.
- Commands/API, IAM/seeds, final RLS/grants and workers/event-consumer/full acceptance remain assigned to ST-9-12..15.

## Security / performance / external gates

Security Advisor after `_171` reports INFO `rls_enabled_no_policy` on private server-side tables; this is not represented as advisor-clean. No ST-9-06-specific security WARN/ERROR blocker was identified.

Performance hardening remains open under `INC-PERF-001`. `INC-GITHUB-GOV-001` remains open for the Production governance gate.

No Meta/WhatsApp setup, WABA/phone IDs, provider secrets, legacy mutation, STAGING or PRODUCTION changes occurred.

## Next gate

`ST-9-07 — Communications Attachments / Entity Links / Locations` remains **PENDIENTE / NO INICIADA** and requires separate explicit approval.
