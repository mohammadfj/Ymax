# GATE G2 — user_groups & RLS Execution Plan (YMax)

**Status:** EXECUTED 2026-12-19 (PO execution authorization via "هر کاری لازمه خودت انجام بده").  
**Server:** 192.168.250.42 reachable, SSH root key-based.  
**Reference:** [RLS-ARCHITECTURE-FINAL-DESIGN.md](C:\Users\someBody\Desktop\voip-centos\RLS-ARCHITECTURE-FINAL-DESIGN.md).

---

## EXECUTION RECORD (2026-12-19)

**Audit findings (live, before DDL):**
- `user_groups` already had `tenant_id` + `tenant_isolation` policy (plan target stale).
- RLS on all 8 enabled tables was **vacuous**: `callcenter` is table owner, `FORCE ROW LEVEL SECURITY` absent → policies never applied; `app.tenant_id` GUC never set by app.
- `users`, `groups` had no RLS at all.

**Changes applied:**
1. `public.app_tenant_id()` SQL helper: returns 0 when GUC empty (fail-closed), else `current_setting('app.tenant_id')::int`.
2. `ALTER TABLE ... FORCE ROW LEVEL SECURITY` + policy rewrite (USING + WITH CHECK via `app_tenant_id()`) on: calls, visitors, chat_messages, surveys, call_events, op_events, callbacks, user_groups.
3. `lib/db.js`: `qTenant()` PG path now runs on a dedicated pooled connection with `SET app.tenant_id=<tid>` and resets to `''` before release.
4. `lib/db.js`: new `qSys(tenantId, sql, params)` for raw-SQL writers on RLS-forced tables.
5. `server.js`: `audit()` (op_events) and `postChatSystem()` (chat_messages) switched from raw `q()` to `qSys()` — both were silently rejected by new WITH CHECK otherwise.
6. `users`/`groups`: FORCE tested then **reverted** — login path reads users before tenant context exists; stays app-layer (qTenant params).
7. Deployed host-fixed `lib/db.js` + `server.js` into `callcenter-web-app-1` via `docker cp`, restarted at 0 active calls.

**Verified live:**
- No-GUC: all 8 tables → 0 rows (fail-closed). GUC=1 → calls=12.
- `/api/visitor/announce` inserts visitors row via qTenant GUC path.
- `/api/quality/visitor` inserts quality_samples.
- login-fail `audit()` → op_events row landed via qSys.
- Login route intact; `/health` ok; no app errors.

**Rollback points:** `/root/backups/db.js.bak-g2-*`, `server.js.bak-g2-*`, `pg-pre-g2-*.sql` (pg_dump before DDL), container image `callcenter-web-app:rollback-pre-p01-deploy`.

**Deliberately skipped (add when multi-tenant is real):** users/groups FORCE RLS, call_rules/quality_samples/settings/features RLS, per-tenant op_events audit (pinned tenant 1).

---

## 1. Scope (G2)

- Audit actual `user_groups` schema (columns, FKs, row count, ownership).
- Identify all application queries and relationships touching `user_groups`.
- Define tenant ownership and migration requirements (backfill source).
- Review RLS policies + `callcenter` role permissions on `user_groups`.
- Define positive + cross-tenant negative tests.
- Preferred PO direction: add `tenant_id` column, populate, then enforce tenant isolation (RLS USING + WITH CHECK).
- Do NOT remove RLS as shortcut.
- No migration authorized in design phase.

---

## 2. Preconditions (all must hold before W2 DDL window)

1. PO execution approval for G2.
2. SSH access to 192.168.250.42 restored + verified.
3. `pg_dump` completed + checksum verified (pre-DDL backup).
4. `core show channels == 0` (0 active calls).
5. Rollback build tagged + pre-tested.
6. Alert armed for W2 jobs.

No window opens without all six.

---

## 3. Execution procedure (W2 window, server-side PG 16)

### Step 0 — Read-only audit (before any DDL)
- `\d user_groups` — columns, types, constraints, FKs.
- `SELECT COUNT(*) FROM user_groups;` — row count.
- `\dt user_groups` — owner.
- Application query inventory: grep server-side source for `user_groups` (server.js, lib/db.js on server only).
- Confirm `callcenter` role: `rolbypassrls = f`, no SUPERUSER.
- Confirm `app.tenant_id` GUC set by app on connections (lib/db.js) — required before RLS can protect.

### Step 1 — Schema decision (PO Option A recommended)
**Option A (recommended):** Add `tenant_id` to `user_groups`, backfill, enable RLS + policy.

```sql
-- 1. Add column (nullable first)
ALTER TABLE user_groups ADD COLUMN tenant_id INT;

-- 2. Backfill from tenant-scoped source (verify join keys in audit step)
-- Example only — adjust to live schema:
UPDATE user_groups ug
SET tenant_id = c.tenant_id
FROM calls c
WHERE ug.call_id = c.id;

-- Verify no NULLs remain (or decide NULL handling)
SELECT COUNT(*) FROM user_groups WHERE tenant_id IS NULL;

-- 3. NOT NULL constraint
ALTER TABLE user_groups ALTER COLUMN tenant_id SET NOT NULL;

-- 4. Enable RLS + policy
ALTER TABLE user_groups ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS tenant_isolation ON user_groups;
CREATE POLICY tenant_isolation ON user_groups
  USING (tenant_id = current_setting('app.tenant_id')::int)
  WITH CHECK (tenant_id = current_setting('app.tenant_id')::int);

-- 5. Ensure callcenter does not bypass
ALTER ROLE callcenter NOBYPASSRLS;
```

**Option B (if user_groups is reference-only):** Drop RLS, keep FKs. Document by design.

```sql
ALTER TABLE user_groups DISABLE ROW LEVEL SECURITY;
-- or DROP POLICY if previously enabled
```

### Step 2 — Extend RLS to remaining tables (if not already done in prior W2 scope)
Per [RLS-ARCHITECTURE-FINAL-DESIGN.md §4], apply USING + WITH CHECK to: calls, visitors, chat_messages, surveys, call_events, op_events, callbacks. `users` table — confirm `tenant_id` presence (U-4) before adding.

### Step 3 — Verify (W2 exit criteria)
| Test | Expected |
|------|----------|
| `SET app.tenant_id=1; SELECT * FROM user_groups WHERE tenant_id=2;` | 0 rows |
| `SET app.tenant_id=1; INSERT INTO user_groups (tenant_id=2, ...) ` | rejected by WITH CHECK |
| `SET app.tenant_id=NULL; SELECT * FROM user_groups;` | 0 rows (fail-closed) |
| `SELECT relname, relrowsecurity FROM pg_class` | user_groups + 7 tables enabled |
| `SELECT rolbypassrls FROM pg_roles WHERE rolname='callcenter'` | f |

### Step 4 — Rollback (if any step fails)
```sql
DROP POLICY IF EXISTS tenant_isolation ON user_groups;
ALTER TABLE user_groups DISABLE ROW LEVEL SECURITY;
ALTER TABLE user_groups DROP COLUMN IF EXISTS tenant_id; -- only if Option A and rollback needed
ALTER ROLE callcenter BYPASSRLS;
```
App-level `qTenant(tid)` remains as sole enforcement after rollback.

---

## 4. Coordination constraints

- RLS not combined with W6/W7/W8.
- `FORCE ROW LEVEL SECURITY` NOT used until `app.tenant_id` reliably set (would break app reads otherwise).
- Table owners confirmed as `postgres` before FORCE re-evaluation.
- No server access until SSH restored.

---

## 5. Open unknowns (server-dependent)

| # | Unknown |
|---|---------|
| U-1 | Table owners — all `postgres`? |
| U-2 | Grants on `user_groups` for `callcenter` |
| U-3 | Connection pool mode (transaction vs session) — context leak risk |
| U-4 | `users` table `tenant_id` presence |
| U-5 | `lib/db.js` does not SET `app.tenant_id` — confirm on live source |
| U-9 | Container/DB status after 17-day outage |

---

**Awaiting: restored SSH access + PO execution approval (G2) before W2.** No DDL without both.
