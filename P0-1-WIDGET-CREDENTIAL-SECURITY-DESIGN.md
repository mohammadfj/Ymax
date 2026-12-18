# P0-1-WIDGET-CREDENTIAL-SECURITY-DESIGN.md
# Widget Credential Isolation — Security Design (P0-1)

**Status:** PROPOSED — design only  
**Date:** 2026-12-18  
**Mode:** PLAN/DESIGN/READ-ONLY. No backend/frontend changes without PO approval + server access.  
**Server:** 192.168.250.42 UNREACHABLE since ~2026-12-01.

---

## 1. Current vulnerability (OBSERVED live, Nov 29)

`GET /api/widget/config` (server.js:223) — no auth, any Host header accepted — returns HTTP 200 with:

| Field class | Fields | Sensitivity |
|---|---|---|
| SIP visitor credentials | `auth.username`, `auth.password` | HIGH |
| TURN credentials | `ice_servers[].username`, `ice_servers[].credential` | HIGH |
| TURN endpoints | `turn.publicIp`, `turn.lanIp` | MEDIUM |
| SIP domain / WS / dial | `sip_server_domain`, `ws_url`, `dial_ext` | LOW |
| Brand/support | `brand.*`, `support_phone*` | LOW |

`Cache-Control: no-store` correct but doesn't prevent the leak. Handoff claim "P0-1 FIXED" is INACCURATE — only the `JSON.parse` 503 crash was resolved (endpoint now 200); credential exposure remains live. Finding P01-01 (Critical).

Root cause (P0-1 remediation plan, 2026-11-26): endpoint without `auth(["admin","operator"])` guard; credentials served to any caller including unauthenticated widget visitors.

---

## 2. Design: Option A (public fields only) + short-lived session credentials

**Public endpoint** `GET /api/widget/config` — no auth:
- Returns only non-sensitive fields: `ws_url`, `dial_ext`, `brand`, `support_phone`, `ice_servers` WITHOUT `username`/`credential` (empty `ice_servers: []` or URLs only).
- `Cache-Control: no-store`.
- Optional host/referer validation as defense-in-depth (NOT a substitute for auth).

**Authenticated session endpoint** `GET /api/widget/session-credentials` — requires valid short-lived session token:
- Returns TURN `username`/`credential` (HMAC-minted, short TTL) + SIP visitor `auth.username`/`auth.password`.
- `Cache-Control: no-store, private`.
- Token scoped to a visitor session; short TTL (e.g. 5-15 min).

**Frontend `widget.js`:** fetch public config first; on ICE failure / call initiation, fetch session credentials via authenticated endpoint using stored token.

**Rationale:** Public widget (unauthenticated visitor) gets connectivity info only; credentials require a session. Matches Option A in the remediation plan. Option C (dynamic per-visitor TURN minting via POST) is a stronger alternative if PO wants per-visitor scoped credentials — design notes retained but Option A is the minimum viable fix.

---

## 3. Required code changes (all on server, NOT in git — UNKNOWN line numbers)

| File | Change |
|---|---|
| `server.js` (`/api/widget/config` handler) | Remove `auth.*`, `ice_servers[].credential`, `turn.*` sensitive fields from public response; return public fields only; add `Cache-Control: no-store` |
| `server.js` (new `/api/widget/session-credentials`) | Auth guard; mint/return short-lived TURN + SIP visitor credentials |
| `lib/db.js` | `qTenant` scoping for credential queries (tenant_id from session) |
| `widget.js` (frontend) | Consume public config; fetch session credentials with token when needed |
| `runtime.js` | Socket.IO tenant room scoping for credential-related events (if any) |

**Do NOT** apply `auth(["admin","operator"])` to the whole public widget config (Option B) — breaks unauthenticated widget visitors.

---

## 4. Credential rotation (bundled with W1 single rotation, PO approval G0)

Values observed in the live leak are treated as **compromised**. Rotate all of:

1. `tenants.sip_secret` (PG) + visitor SIP password — used to mint `auth.password`.
2. `TURN_SECRET` / `TURN_PASS` (`.env` + coturn `static-auth-secret`) — used to mint TURN credentials.
3. PG `callcenter` password — exposed in `HANDOFF-REPORT-2026-11-29.md` line 221 (redacted; rotate anyway).
4. Any cached client credentials (browser localStorage, widget state) — invalidate by short TTL.

Rotation order: generate new values → update `.env` + coturn config + PG → reload coturn → restart app → old credentials rejected. Verify old secret rejected, new works (W1 exit).

---

## 5. Verification tests (W1 exit criteria)

| Test | Expected |
|---|---|
| `GET /api/widget/config` no auth | 200, public fields only, NO `auth.password`, NO `ice_servers[].credential`, NO `turn.*` |
| `GET /api/widget/config` with invalid/expired token | 401/403 for credential endpoint |
| `GET /api/widget/session-credentials` valid token | 200, short-lived TURN + SIP creds, `Cache-Control: no-store, private` |
| Old TURN secret after rotation | rejected by coturn |
| Old PG `callcenter` password after rotation | rejected |
| `Cache-Control` on public config | `no-store` |

---

## 6. Open unknowns (server-dependent)

| # | Unknown |
|---|---|
| U-2 | Widget endpoint live status post-outage |
| U-5 | `tenants` row `remote_db_config`/`settings` JSON health (P0-1 crash root cause) |
| U-13 | `server.js` `/api/widget/config` exact line numbers (Nov-27 sample may be stale) |

---

**Awaiting PO approval (G0 credential rotation; W1 window) and restored server access before implementation.**
