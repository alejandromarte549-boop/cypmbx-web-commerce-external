# PH-9 Full Acceptance Matrix — T2H-001..T2H-026

Scope: DEV technical acceptance against canonical `14B_CONTRATOS_CRM_WHATSAPP_CHATBOT`. Real Meta/WhatsApp connectivity, WABA/phone IDs and provider secrets remain external Production gates. Provider behavior is certified through internal contracts, idempotency boundaries and synthetic DEV fixtures only.

| Test | Canonical acceptance control | Automated evidence |
|---|---|---|
| T2H-001 | Same webhook repeated produces one logical effect | ST-9-15 canonical inbound suite + webhook uniqueness |
| T2H-002 | Duplicate provider message produces one logical message | ST-9-15 canonical inbound suite + `messages_provider_uq` |
| T2H-003 | New WhatsApp number creates/resolves Party + prospect + conversation from first message | ST-9-15 canonical inbound worker suite |
| T2H-004 | Existing Party returning by normalized contact is reused; prior context is not duplicated | ST-9-15 canonical inbound worker suite |
| T2H-005 | Same Party may hold multiple valid opportunities | ST-9-03 behavioral suite |
| T2H-006 | Invalid pipeline transition is rejected server-side | ST-9-02 + ST-9-12 suites |
| T2H-007 | `PRODUCT_SELECTED` without selected product/interest is rejected | ST-9-15 canonical stage-requirements suite |
| T2H-008 | `FOLLOW_UP` without due Tasks-owned next action is rejected | ST-9-15 canonical stage-requirements suite |
| T2H-009 | `LOST` without loss reason is rejected; `OTHER` requires explanation | ST-9-06 closure suite + ST-9-15 canonical stage-requirements suite |
| T2H-010 | Round Robin eligibility excludes inactive/out-of-shift/leave/suspended/over-capacity seller | ST-9-15 canonical eligibility primitive suite; ST-9-04 candidate snapshot structures |
| T2H-011 | Concurrent assignment permits only one active assignment | ST-9-04 behavioral suite + partial unique constraint |
| T2H-012 | Returning Party can prefer eligible prior seller affinity | ST-9-04 behavioral suite |
| T2H-013 | Leader reassignment preserves history and reason | ST-9-04 behavioral suite |
| T2H-014 | Invalid DRAFT bot graph cannot publish | ST-9-08 structural/behavioral suite |
| T2H-015 | Unapproved flow cannot publish | ST-9-08 behavioral suite |
| T2H-016 | Existing bot session remains pinned to its original flow version | ST-9-09 behavioral suite |
| T2H-017 | Human handoff pauses bot atomically | ST-9-09 behavioral suite |
| T2H-018 | Forbidden sensitive bot action is rejected | ST-9-09 behavioral suite |
| T2H-019 | Allowed Sales quotation bot action retry creates one quotation | ST-9-15 Sales-owned bot quotation worker suite + bot action idempotency |
| T2H-020 | First quotation event activates one Customer profile and CRM projects it once | ST-9-15 Customer activation + CRM projection worker suite |
| T2H-021 | Attachment remains linked to canonical Documents record and correct message | ST-9-07 message extensions suite |
| T2H-022 | Outbound retry creates one logical message | ST-9-15 outbound worker idempotency suite |
| T2H-023 | Seller cannot read another seller opportunity without authorized scope | ST-9-14 RLS fail-closed suite |
| T2H-024 | SLA worker rerun does not duplicate Tasks request/escalation intent | ST-9-15 SLA inbox/outbox dedupe suite |
| T2H-025 | Missing provider campaign/ad metadata remains valid and is not fabricated | ST-9-06 attribution suite |
| T2H-026 | Recovery preserves original opportunity and links recovered opportunity | ST-9-06 recovery suite |

## Final DEV gates

- All ST-9-01..ST-9-15 structural/behavioral suites run after a clean local reset.
- The dedicated canonical verifier and canonical behavioral suite run after `_180` + `_181`.
- `crm` and `communications` remain private; browser access remains curated through `api` only.
- ST-9-15 reuses Foundation `events.outbox`, `events.inbox` and `events.dead_letters`; it creates no duplicate event infrastructure or new CRM/Communications SoR tables.
- Worker interfaces are server-only (`app_worker`), idempotent and fail closed.
- Customer profile activation remains Customer-owned; CRM only consumes/projects the resulting profile identity.
- Sales quotation creation from bot remains Sales-owned and keyed by bot action execution idempotency.
- Realtime remains Private Broadcast and is never a command source.
- No real Meta/WhatsApp account, WABA, phone number, token or provider secret is created by PH-9.
