# MULTI-TENANT-IMPLEMENTATION-STAGE-DESIGN.md
# Multi-Tenant Implementation Stage Design (YMax Phase 4)

**Status:** PROPOSED — design only  
**Date:** 2026-12-18  
**Mode:** PLAN/DESIGN/READ-ONLY. No activation without PO sign-off (G10) + server access.  
**Server:** 192.168.250.42 UNREACHABLE since ~2026-12-01.

---

## 1. Readiness verdict: NOT READY for multi-tenant activation

**Hard blockers (must be resolved before W5/W6):**

| Blocker | Finding | Severity |
|---|---|---|
| `|| 1` fail-open fallbacks (~15 sites) | MT-02 / G-1 | Important |
| `tenantResolver` inactive (single-tenant id=1 everywhere) | MT-02 / G-1 | Important |
| `user_groups` RLS vacuous (no `tenant_id`) | RLS-01 / A-1 / MT-01 | Important |
| No `WITH CHECK` on RLS policies | RLS-02 | Nit |
| `POST /api/tenants` not implemented | MT-03 | Medium |
| No staging environment | F-1 | Important |
| Asterisk per-tenant resources not implemented | extension namespacing, dialplan contexts, queues, recordings | Important |

**Readiness gate G9:** staging evidence (2-tenant: cross-tenant query → 0 rows/404; Socket.IO cross-room dropped; provisioning parity). **Activation gate G10:** PO sign-off based on G9.

---

## 2. Stage 4a — Fail-closed multi-tenant (inert under feature flag), W5

**Gate:** GAP-1 verified on server; staging defined (G8); Phase-2B residue cleanup.

### 2.1 Remove `|| 1` fallbacks → fail-closed

Locations (~15 sites across `runtime.js`, `server.js`, widget paths — line numbers from Nov-27 sample, STALE until server access):

| Location | Pattern | Fix |
|---|---|---|
| Records endpoint | `req.user.tenant_id \|\| 1` | Missing/invalid → 401/404 |
| Socket.IO | `c.tenant_id \|\| 1` (~15 sites) | Unresolvable → 401, never tenant 1 room |
| Widget config | `req.tenantId \|\| 1` | No host/tenant → 401/404 |

**Implementation:** behind feature flag `multi_tenant` (OFF by default). Fail-closed code paths active only when flag ON.

### 2.2 Activate `tenantResolver`

JWT `tenant_id` claim → subdomain → `?tenant=` → default 1 (currently). Change default to 401/404 when flag ON. Verify JWT `tenant_id` claim present on all authenticated requests.

### 2.3 `POST /api/tenants` + auto-provision

Create tenant row + auto-provision SIP extensions + DB per tenant. Behind flag.

### 2.4 Extend pg2mariadb converter + RLS DDL for tenant schemas

Mirror parity after tenant-2 creation: row counts + checksum; spool-vs-DB check.

### 2.5 RLS DDL additions

- `users` table (GAP-4 — confirm `tenant_id` presence first).
- `user_groups` per G2 decision.
- `WITH CHECK` on all policies.

### 2.6 2-tenant staging validation

Cross-tenant query → 0 rows/404; Socket.IO cross-room dropped; provisioning parity check.

**Exit G9:** staging evidence produced. NO activation.

---

## 3. Stage 4b — Activation (PO-gated, irreversible), W6

**Gate:** G10 PO sign-off based on G9; G6 audit of all active session/JWT sources for `tenant_id` claim (claim-less → 403/404 immediately).

**Action:** Flip `tenantResolver` flag ON. Verify `tenant_id` enforced in prod. Own window — no co-scheduling.

**Irreversible:** once flag ON and tenant 2 exists, cannot revert to single-tenant id=1 without data migration.

---

## 4. Per-tenant PBX resources (design, not implemented)

| Resource | Naming pattern | Status |
|---|---|---|
| Extensions | `<slug>_<ext>` | NOT implemented |
| Dialplan contexts | `from-internal-<slug>` | NOT implemented |
| Queues | `<slug>_support` | NOT implemented |
| Recording spool | per-tenant path | NOT implemented |
| Visitor sessions | per-tenant | NOT implemented |

**Residue cleanup (Phase-2B test data):** ext 1000-1005 overlap tenant 1; test users id 12, 13; spool blocks; queue support-3. Clean before W5 staging seed.

---

## 5. Multi-tenant on MariaDB mirror

pg2mariadb converter must handle tenant schemas after tenant-2 creation. Parity check: row counts + checksum PG vs MariaDB. Mirror remains backup-only (never primary).

---

## 6. Open unknowns (server-dependent)

| # | Unknown |
|---|---|
| U-1 | Backend source line numbers for `|| 1` sites (stale) |
| U-4 | Container status after 17-day outage |
| U-5 | `tenants` row JSON health |
| U-18 | JWT `tenant_id` claim presence on live requests |

---

**Awaiting PO decisions (G2, G8, G10) and restored server access before W5/W6.**
