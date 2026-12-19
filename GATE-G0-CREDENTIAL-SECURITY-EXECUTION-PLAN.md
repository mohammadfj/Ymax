# GATE G0 — Credential & Security Execution Plan (YMax)

**Status:** APPROVED FOR DESIGN AND PLANNING ONLY (PO decision, pasted_content id=b79a).  
**Mode:** PLAN/READ-ONLY. No credential rotation, no production code/config change, no server write.  
**Server:** 192.168.250.42 UNREACHABLE since ~1 Dey 1405 (2026-12-01). Execution BLOCKED until SSH restored + PO execution approval.  
**Secret values:** Never printed.

---

## 1. Scope (G0)

- `tenants.sip_secret` rotation (PG `tenants` row id=1) — tied to P0-1 widget leak (Critical).
- `TURN_SECRET` / `TURN_PASS` review & rotation (coturn `static-auth-secret`).
- PostgreSQL `callcenter` password rotation (PG role `callcenter`, PG 16).
- Removal of sensitive credentials from public Widget API responses (`/api/widget/config` → public fields only; credentials via scoped short-TTL token endpoint).
- P0-3 trusted proxy & rate-limit configuration review (no execution yet).

**Constraint from PO:** Do not rotate multiple credentials blindly or simultaneously. Identify consumer + dependency before each rotation. Separate public Widget Configuration Visitor Session from temporary credentials. No Admin auth required for public Widget visitors. Origin/Referer validation ≠ authentication.

---

## 2. Preconditions (all must hold before W1 window opens)

1. PO execution approval for G0 (separate from design approval).
2. SSH access to 192.168.250.42 restored and verified (read-only first).
3. `pg_dump -h 127.0.0.1 -U callcenter -d callcenter` completed + checksum verified (backup file recorded).
4. `core show channels == 0` (0 active calls) — Asterisk CLI.
5. Rollback build tagged + pre-tested (app container image tagged `rollback-pre-g0`).
6. Alert armed for W1 jobs.

No window opens without all six.

---

## 3. Execution procedure (W1 window, server-side)

All steps run on `192.168.250.42` as root or via `docker exec` into `callcenter-web-app-1` / `callcenter-web-pbx-1` / coturn container.

### Step 0 — Read-only audit (before any write)
- Read `/opt/callcenter-web/.env` key names only (values REDACTED): `CC_DB_PASS`/`DB_PASS`, `CC_TURN_SECRET`, `CC_VISITOR_SIP_PASS`, JWT signing key presence.
- Confirm `tenants` table schema + row id=1 (`sip_secret` column present).
- Confirm coturn container name + `static-auth-secret` location.
- Record current `lastok` age for MariaDB sync (informational only).

### Step 1 — Generate new values (offline scratch machine, never print)
- New PG `callcenter` password.
- New `TURN_SECRET`/`TURN_PASS`.
- New `tenants.sip_secret`.

### Step 2 — Apply (single W1 window, 0 active calls)
1. `ALTER ROLE callcenter WITH PASSWORD '<new>'` on PG 16 (record old hash only, do not print).
2. Update `/opt/callcenter-web/.env`: `CC_DB_PASS`, `CC_TURN_SECRET`, `CC_VISITOR_SIP_PASS`.
3. Update coturn `static-auth-secret` + reload coturn (`turnserver -c reload` or HUP — verify live method, UNKNOWN U-15).
4. `UPDATE tenants SET sip_secret = '<new>' WHERE id = 1`.
5. Restart app container (`docker restart callcenter-web-app-1`) — only at 0 active calls.

### Step 3 — Verify (W1 exit criteria)
| Check | Expected |
|-------|----------|
| Old TURN secret rejected by coturn | coturn rejects ALLOCATE with old secret |
| New TURN secret works | `turnutils_uclient` ALLOCATE succeeds |
| App connects to PG with new password | `/health` → `db:ok` |
| Widget endpoint returns no creds unauthenticated | `GET /api/widget/config` → 200, public fields only, credentials empty/null |
| New widget session-credentials endpoint works | short-TTL token → TURN creds + SIP pass |
| `lastok` updated / sync alert armed | next MariaDB sync cycle armed |

### Step 4 — Invalidate client credentials
- Short TTL on new TURN/SIP creds ensures cached old creds expire (browser localStorage, no purge store).

---

## 4. Rollback (if any W1 step fails or PO aborts)

1. Restore previous `.env` from backup (`.env.before-g0`).
2. `ALTER ROLE callcenter WITH PASSWORD '<old>'` (old hash recorded pre-change).
3. Restore coturn `static-auth-secret` + reload.
4. `UPDATE tenants SET sip_secret = '<old>' WHERE id = 1`.
5. Restart app container at 0 active calls.
6. Record rollback in change log.

---

## 5. Coordination constraints

- Single rotation window (W1): C1 + C2 + C3/C4 rotated together to minimize windows. Do NOT rotate C2 separately from P0-1 widget fix — old TURN creds would still be issuable by unfixed widget.
- Not combined with W6/W7/W8 (multi-tenant, MariaDB 10.x cutover, OS migration).
- Do NOT promote MariaDB to primary.
- No server access until SSH restored.

---

## 6. Open unknowns (server-dependent)

| # | Unknown |
|---|---------|
| U-1 | Backend source / `.env` exact key names (not in git) |
| U-2 | `.env` contents post-outage |
| U-14 | JWT signing key (C5) existence + location |
| U-15 | coturn reload method (HUP vs config reload vs restart) on live build |
| U-9 | Container status after 17-day outage |

---

**Awaiting: restored SSH access + PO execution approval (G0) before W1.** No implementation without both.
