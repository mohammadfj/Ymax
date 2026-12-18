# P0-SECURITY-INDEPENDENT-REVALIDATION (WS-04)

**Audit date:** 2026-11-29 | **Mode:** read-only | **Live access:** available (curl, no secret values printed)
**Verdict:** **P0-1 is NOT remediated.** `/api/widget/config` returns visitor SIP password + TURN credentials in plain text to any caller without authentication. P0-2/P0-3/P0-4 implemented in code but not independently verified against live code (backend source not in repo). R6 (`|| 1` fail-open) remains latent across ~15 call sites.

---

## P0-1 — Widget Credential Exposure (CREDENTIAL LEAK CONFIRMED LIVE)

### Endpoint behavior (OBSERVED live)

`GET http://127.0.0.1:3006/api/widget/config` (no auth, any Host header)

| Field class | Field(s) found | Sensitivity | Status |
|---|---|---|---|
| SIP visitor credentials | `auth.username`, `auth.password` | HIGH | **EXPOSED — plain text** |
| TURN credentials | `ice_servers[].username`, `ice_servers[].credential` | HIGH | **EXPOSED — plain text** |
| TURN endpoints | `turn.publicIp`, `turn.lanIp` | MEDIUM | likely exposed |
| SIP domain | `sip_server_domain` | LOW | exposed |
| Media/WebSocket | `ws_url`, `dial_ext` | LOW | exposed |
| Brand/support | `brand.*`, `support_phone*` | LOW | exposed |

- **Authentication:** NONE. Endpoint is public.
- **Cache-Control:** `no-store` (correct — does not cache credentials, but doesn't prevent the leak).
- **Host header gating:** Returns 200 even with `Host` not matching `192.168.250.42` — no meaningful host restriction.

### Findings

**P01-01 (OBSERVED, critical):** `/api/widget/config` exposes visitor SIP password (`auth.password`) and TURN credentials (`ice_servers[].credential`) without authentication. Handoff claim "P0-1 FIXED + Bug Removed" is **INACCURATE** for credential isolation — only the JSON.parse crash (503→200) was resolved; the underlying credential exposure remains.

**P01-02 (OBSERVED, medium):** `Cache-Control: no-store` correctly applied (handoff claim confirmed for this sub-item).

**P01-03 (OBSERVED, low):** No host/header restriction — any network caller can retrieve credentials.

### Required remediation (per P0-1 remediation plan, Option A or C)

- Separate public fields (`ws_url`, `dial_ext`, `brand`, `support_phone`) from credentials (`auth.*`, `ice_servers[].credential`).
- Serve TURN/SIP credentials only via an authenticated, short-lived session endpoint.
- Remove credentials from the public widget config response.

### Credential rotation (do not execute without PO approval)

- Values observed in this audit are **not reproduced here** but were present in live response. The visitor SIP password and TURN credentials should be treated as **compromised** and rotated: `sip_secret` in `tenants` table, `TURN_SECRET`/`TURN_PASS` in `.env`, and any cached client credentials.

---

## P0-2 — Records IDOR (IMPLEMENTED, NOT LIVE-VERIFIED)

- **Code:** `server.js:474` — `GET /api/records/:uniqueid`, `auth(["admin","operator"])` + `qTenant(req.user.tenant_id || 1, "SELECT id FROM calls WHERE tenant_id=:tid AND unique_id=? LIMIT 1")` → 404 if not owned.
- **Status:** Implemented per plan (P0-2-RECORDS-AUTHORIZATION-PLAN.md).
- **Latent gap:** `req.user.tenant_id || 1` — fail-open to tenant 1 if JWT claim missing.
- **Not live-verified** in this audit (backend source not git-tracked; live curl with a token would require printing secrets).
- **Verdict:** PLAN ONLY — not independently confirmed against live code.

---

## P0-3 — Login Rate Limiting (DOCUMENTED, NOT LIVE-VERIFIED)

- `POST /api/auth/login` → `loginGuard` middleware from `lib/loginguard`.
- Reported: `trust proxy = loopback`, IP source `req.ip`, 5 req/min per IP, 15-min lockout.
- **Not live-verified** — plan document tagged PLAN ONLY.
- **Constraint:** Nginx reverse proxy in front; `trust proxy` must match actual Nginx IP, not blanket `true`.
- **Verdict:** DOCUMENTED claim — not independently confirmed.

---

## P0-4 — Socket.IO Tenant Isolation (PARTIALLY IMPLEMENTED)

- `io.use` middleware derives `tid`, joins `tenant:<tid>`, `adminRoom(tid)`, `opsRoom(tid)`, `opChan(tid, ext)`.
- Events use room-scoped emits (`io.to(adminRoom(tid))`, etc.) — no bare `io.emit` observed.
- **Latent `|| 1`:** ~15 call sites use `c.tenant_id || 1` → fail-open to tenant 1 once tenant 2+ exists.
- **DM cross-tenant join check:** deferred to Phase 2B.
- **Verdict:** Partial — rooms tenant-scoped, but fail-open `|| 1` fallbacks remain latent (R6 in risk register marked RESOLVED, but code-level `|| 1` sites remain per P0-4 plan).

---

## P0-5 — RLS + MariaDB (SEE WS-02 / WS-03)

- RLS applied on 8 tables; `callcenter` NOBYPASSRLS. Verified live.
- `user_groups` included in RLS but lacks `tenant_id` → vacuous policy (RLS-01 finding).

---

## Summary table

| P0 | Item | Live status | Blockers |
|---|---|---|---|
| P0-1 | Widget credential leak | **NOT FIXED** — creds still returned publicly | Remove creds from public response; rotate exposed values |
| P0-2 | Records IDOR | Implemented per plan; `|| 1` latent | Verify against live code |
| P0-3 | Login rate limit | Documented; not live-verified | Verify `trust proxy` matches Nginx IP |
| P0-4 | Socket.IO isolation | Rooms scoped; `|| 1` latent (~15 sites) | Remove fail-open fallbacks before multi-tenant |
| P0-5 | RLS + MariaDB | Live-verified RLS; `user_groups` vacuous | Fix RLS DDL on `user_groups` |

**Evidence:** Live `curl` field-names output (values redacted); `P0-1-WIDGET-CREDENTIAL-REMEDIATION-PLAN.md`; `P0-2-RECORDS-AUTHORIZATION-PLAN.md`; `P0-3-LOGIN-RATE-LIMIT-PLAN.md`; `P0-4-SOCKETIO-ISOLATION-PLAN.md`; `tools/rls_ddl.sql`.