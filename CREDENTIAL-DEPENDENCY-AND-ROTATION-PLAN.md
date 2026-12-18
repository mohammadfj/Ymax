# CREDENTIAL-DEPENDENCY-AND-ROTATION-PLAN.md
# Credential Inventory, Dependencies, and Rotation Plan (YMax)

**Status:** PROPOSED — plan only  
**Date:** 2026-12-18  
**Mode:** PLAN/READ-ONLY. No credential changes without PO approval (G0) + server access.  
**Secret values:** Never printed in this document or any output.

---

## 1. Credential inventory (key names only — values REDACTED)

| # | Credential | Location | Used by | Rotate trigger |
|---|---|---|---|---|
| C1 | PG `callcenter` password | `/opt/callcenter-web/.env` (`CC_DB_PASS`/`DB_PASS`) + PG role | App DB connections | Exposed in HANDOFF-REPORT line 221 (D-1, Critical) |
| C2 | `TURN_SECRET` / `TURN_PASS` | `/opt/callcenter-web/.env` (`CC_TURN_SECRET`) + coturn `static-auth-secret` | TURN credential minting | Not rotated since 2026-11-27 (TURN-02, Medium) |
| C3 | `tenants.sip_secret` | PG `tenants` table, row id=1 | Visitor SIP password minting | Tied to P0-1 widget leak (Critical) |
| C4 | Visitor SIP password | Derived from `tenants.sip_secret` | Widget `auth.password` | Tied to P0-1 widget leak (Critical) |
| C5 | App session/JWT signing key | `/opt/callcenter-web/.env` | `tenantResolver`, auth | Review |
| C6 | Nginx / TLS certs | Nginx container | HTTPS | Review |
| C7 | Asterisk `sip_secret` per tenant | PG `tenants.sip_secret` + PJSIP | Asterisk auth | Tied to C3 |
| C8 | coturn realm/users | coturn config | TURN auth | Tied to C2 |

**Note:** Backend source (`server.js`, `lib/db.js`, `.env`) is NOT in git — lives on server only. Inventory values not verified post-outage (U-1, U-2).

---

## 2. Dependency graph

```
PG callcenter password (C1) ──► app DB access
TURN_SECRET (C2) ──► coturn static-auth-secret ──► TURN creds minted by app ──► widget/browser
tenants.sip_secret (C3) ──► visitor SIP password (C4) ──► widget auth ──► Asterisk PJSIP
JWT signing key (C5) ──► session tokens ──► /api/widget/session-credentials ──► C2 + C4 delivery
```

Rotation of C2 invalidates all outstanding TURN credentials (short TTL mitigates). Rotation of C3/C4 invalidates visitor SIP credentials. Rotation of C1 requires app restart to reconnect PG pool.

---

## 3. Rotation procedure (single W1 window, PO approval G0)

**Prerequisites:** PO approval; pg_dump + checksum verified; `core show channels == 0`; rollback build tagged; alert armed.

**Step 1 — Generate new values (offline, scratch):**
- New PG `callcenter` password.
- New `TURN_SECRET`/`TURN_PASS`.
- New `tenants.sip_secret` (PG row update).

**Step 2 — Apply (server):**
1. Update `.env` (`CC_DB_PASS`, `CC_TURN_SECRET`, `CC_VISITOR_SIP_PASS`).
2. `ALTER ROLE callcenter WITH PASSWORD '<new>'` on PG 16.
3. Update coturn `static-auth-secret` + reload coturn (no restart — `turnserver -c` reload or HUP).
4. `UPDATE tenants SET sip_secret = '<new>' WHERE id = 1`.
5. Restart app container (`docker restart callcenter-web-app-1`) — only at 0 active calls.
6. Old credentials rejected: test old TURN secret → coturn rejects; old PG password → connection refused.

**Step 3 — Verify (W1 exit):**
- Old TURN secret rejected by coturn.
- New TURN secret works (`turnutils_uclient` ALLOCATE).
- App connects to PG with new password (`/health` → db:ok).
- Widget endpoint returns no creds unauthenticated (P0-1 fix).

**Step 4 — Invalidate client credentials:**
- Short TTL on new TURN/SIP creds ensures cached old creds expire.
- No client credential store to purge (browser localStorage — short TTL handles it).

---

## 4. Rollback

1. Restore previous `.env` from backup.
2. `ALTER ROLE callcenter WITH PASSWORD '<old>'`.
3. Restore coturn `static-auth-secret` + reload.
4. `UPDATE tenants SET sip_secret = '<old>'`.
5. Restart app.

Backups: `.env.before-p0-1-rotation` exists (session memory). PG role change is not backed up by file backup — record old password hash before change (do not print).

---

## 5. Coordination constraints

- **Single rotation window (W1):** C1 + C2 + C3/C4 rotated together to minimize windows. Do NOT rotate C2 separately from P0-1 widget fix — old TURN creds would still be issuable by unfixed widget.
- **Not with W6/W7/W8:** Credential rotation not combined with multi-tenant activation, MariaDB 10.x cutover, or OS migration.
- **DO NOT promote MariaDB to primary** (protocol #9).
- **No server access** until SSH to 192.168.250.42 restored.

---

## 6. Open unknowns (server-dependent)

| # | Unknown |
|---|---|
| U-1 | Backend source / `.env` exact key names and values (not in git) |
| U-2 | `.env` contents post-outage |
| U-14 | Whether C5 (JWT signing key) exists and where |
| U-15 | coturn reload method (HUP vs config reload vs restart) on live build |

---

**Awaiting PO approval (G0) and restored server access before any rotation.**
