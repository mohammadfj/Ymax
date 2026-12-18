# MULTI-TENANT-READINESS-INDEPENDENT-ASSESSMENT (WS-08)

**Audit date:** 2026-11-29 | **Mode:** read-only | **Live access:** available (psql schema, tenant table)
**Verdict:** Schema is multi-tenant-aware; application layer is single-tenant with fail-open `|| 1` fallbacks. RLS is active but has a latent defect on `user_groups` (no `tenant_id` column). **Not ready to activate multi-tenancy** — `|| 1` fallbacks must be removed before a second tenant is introduced.

---

## 1. Tenant schema (OBSERVED live)

- `tenants` table: 1 row (`id=1`, slug `acme`, `sip_ext_start=2000`, `sip_ext_end=2002`, queue `acme`, `sip_secret` populated via migration 005).
- `tenants.sip_secret` column exists (VARCHAR(128)) — used by DB-driven PJSIP generator to hash per-tenant endpoint/visitor passwords.
- Tenant-scoped tables (with `tenant_id` column): calls, visitors, chat_messages, surveys, call_events, op_events, callbacks, users(?).
- Non-tenant tables: features, groups, migrations, quality_samples, settings.
- `user_groups` has **no** `tenant_id` (join table, covered via FKs).

## 2. Application-layer tenancy

| Component | Tenant-aware? | Status |
|---|---|---|
| `tenantResolver` middleware | Exists (JWT `tenant_id` → subdomain → `?tenant=` → default 1) | **Not active** in production |
| `qTenant(tid, sql, params)` helper | Appends `tenant_id=:tid` to WHERE | Exists |
| JWT `tenant_id` claim | Assumed | Not re-verified live |
| API query scoping | Partial | Records tenant-scoped; widget still leaks creds (P0-1) |
| PostgreSQL RLS | Active on 8 tables | Verified live; `user_groups` defect (RLS-01) |
| Socket.IO rooms | Tenant-scoped | `tenant:<tid>`, `adminRoom(tid)`, `opsRoom(tid)`, `opChan(tid,ext)` |
| Socket.IO `|| 1` fallbacks | **~15 sites** | Fail-open to tenant 1 — **must become fail-closed** |
| Asterisk extension namespacing | Designed (`<slug>_<ext>`) | Not implemented for 2+ tenants |
| Dialplan contexts | Designed per-tenant (`from-internal-<slug>`) | Not implemented |
| Queues | Designed (`<slug>_support`) | Not implemented |
| Recordings | Designed per-tenant spool path | Not implemented |
| Visitor sessions | Designed per-tenant | Not implemented |
| TURN credential issuance | Per-tenant minting in code | Working but auth not reliably passing (TURN review) |
| Provisioning API (`POST /api/tenants`) | Design only | **Not implemented** |

## 3. Fail-open risks (blocking for 2+ tenants)

| Location | Expression | Impact |
|---|---|---|
| Records endpoint | `req.user.tenant_id \|\| 1` | Missing JWT claim → leaks to tenant 1 |
| Socket.IO (~15 sites) | `c.tenant_id \|\| 1` | Unresolvable callers → join tenant 1 room |
| Widget config | `req.tenantId \|\| 1` | No host/tenant → resolves to tenant 1 |

**All three must become fail-closed (missing/invalid tenant → 401/404, never tenant 1) before a second tenant is introduced.**

## 4. What's needed before Phase 2B

| Pre-requisite | Status |
|---|---|
| P0 security complete | PARTIAL — P0-1 widget creds still leak; P0-2/3/4 implemented per plan but not live-verified |
| `|| 1` fallbacks removed | NOT DONE |
| Fail-closed tenant resolution verified | NOT DONE |
| RLS `user_groups` defect fixed | NOT DONE |
| RLS `WITH CHECK` added (write protection) | NOT DONE |
| Cross-tenant join tests (2-tenant staging) | NOT DONE |
| Multi-tenant test data | Not available (single tenant in production) |

## 5. Readiness verdict

**NOT READY for multi-tenant activation.** Single-tenant fallback `id=1` is a hard blocker. Pre-requisites (per `MULTI-TENANT-READINESS-ASSESSMENT.md`): P0 complete + DB decision (done — PG active) + ADR-001 finalized (done) + `|| 1` fallbacks removed + fail-closed verification. Only the last two remain.

## 6. Findings

**MT-01 (OBSERVED, important):** `user_groups` has RLS enabled but no `tenant_id` column → policy vacuous (see RLS-01).

**MT-02 (DOCUMENTED, important):** ~15 `|| 1` fail-open fallback sites in `runtime.js` + `server.js` + widget paths. Block multi-tenant.

**MT-03 (OBSERVED, medium):** `POST /api/tenants` provisioning not implemented. No way to create tenant 2 without manual SQL.

**MT-04 (DOCUMENTED, nit):** No `WITH CHECK` on RLS policies → INSERTs into other tenants not blocked.

**Evidence:** Live `psql` table listing; `tenants` row; `tools/rls_ddl.sql`; `MULTI-TENANT-READINESS-ASSESSMENT.md`; `ARCHITECTURE.md`; `ADR-001-MULTI-TENANT-DB.md`.