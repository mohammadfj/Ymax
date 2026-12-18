# RLS-ARCHITECTURE-FINAL-DESIGN.md
# PostgreSQL Row-Level Security — Final Design (YMax)

**Status:** PROPOSED — awaiting PO approval (G2 for user_groups)  
**Date:** 2026-12-18  
**Mode:** PLAN/DESIGN ONLY. No DDL execution without PO approval + server access.  
**Evidence labels:** OBSERVED / DOCUMENTED / INFERRED / UNKNOWN. Server 192.168.250.42 UNREACHABLE since ~2026-12-01.

---

## 1. Current state (OBSERVED, live-verified Nov 29)

| Item | Value |
|---|---|
| PG version | 16 (`/usr/local/pgsql16`) |
| Database | `callcenter` |
| App role | `callcenter`, `rolbypassrls = f` (NOBYPASSRLS) |
| Superuser | `postgres`, `rolbypassrls = t` (bypasses RLS — expected) |
| RLS enabled on | 8 tables: calls, visitors, chat_messages, surveys, call_events, op_events, callbacks, user_groups |
| Policy | `tenant_isolation` USING `tenant_id = current_setting('app.tenant_id')::int` |
| `WITH CHECK` | None on any policy |
| `FORCE ROW LEVEL SECURITY` | Applied then REVERTED (would break app: `q()`/`qTenant()` never SET `app.tenant_id`) |
| GUC `app.tenant_id` | NOT set by app code (INFERRED — backend source on server only) |
| Table ownership | UNKNOWN (not re-verified live) |
| Grants | UNKNOWN |

`user_groups` defect (OBSERVED): RLS enabled but NO `tenant_id` column → policy vacuous (match 0 rows). Finding RLS-01 / MT-01.

---

## 2. Design goals

1. **DB-level tenant isolation** as defense-in-depth alongside app-level `qTenant(tid)` scoping.
2. **Fail-closed reads:** missing/invalid `app.tenant_id` → 0 rows (not cross-tenant leak).
3. **Fail-closed writes:** `WITH CHECK` blocks INSERT/UPDATE into another tenant's rows.
4. **No app breakage:** `app.tenant_id` must be SET on every app connection before tenant-scoped queries.
5. **Rollback path:** DROP policies → app-level only.

---

## 3. Connection-level tenant context (REQUIRED before RLS can protect)

`current_setting('app.tenant_id')` returns NULL when unset → `NULL = ...::int` → NULL → USING fails → 0 rows (fail-closed for reads). But `|| 1` fallbacks in app code bypass this at the app layer.

**Required implementation (in `lib/db.js`, not in git — on server only):**

```js
// Before every tenant-scoped qTenant call, within the same transaction:
await q("SELECT set_config('app.tenant_id', $1, true)", [String(tenantId)]);
// then qTenant(tid, sql, params)
```

- `set_config(..., true)` = `SET LOCAL` (transaction-local, resets at commit/rollback).
- If using pgBouncer **transaction mode**: `SET LOCAL` resets per transaction — safe, no leak.
- If using pgBouncer **session mode** or raw pooled connections: tenant context can leak across pooled connections unless explicitly reset (`SET app.tenant_id = ''` or `RESET app.tenant_id`) on connection return. UNKNOWN which mode is in use — verify live.
- `q()` (non-tenant) queries must NOT set `app.tenant_id` (admin/system queries bypass tenant scoping intentionally).

**Do NOT use `FORCE ROW LEVEL SECURITY`** until `app.tenant_id` is reliably set: table owners bypass RLS unless FORCE, but FORCE with unset GUC breaks all app reads (0 rows). Re-evaluate FORCE only after GUC-setting is proven in lib/db.js and table owners confirmed as `postgres`.

---

## 4. Final DDL (tenant-scoped tables)

```sql
-- Run as superuser (postgres) against `callcenter` DB.
-- Backup first: pg_dump -h 127.0.0.1 -U callcenter -d callcenter > /root/backups/pre-rls-$(date +%F).sql
-- Gate: PO approval (G2 for user_groups); 0 active calls; rollback tagged.

-- 1. Enable RLS
ALTER TABLE calls        ENABLE ROW LEVEL SECURITY;
ALTER TABLE visitors     ENABLE ROW LEVEL SECURITY;
ALTER TABLE chat_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE surveys      ENABLE ROW LEVEL SECURITY;
ALTER TABLE call_events  ENABLE ROW LEVEL SECURITY;
ALTER TABLE op_events    ENABLE ROW LEVEL SECURITY;
ALTER TABLE callbacks    ENABLE ROW LEVEL SECURITY;

-- user_groups: PO decision G2 — add tenant_id (recommended) OR drop RLS.
-- ALTER TABLE user_groups ENABLE ROW LEVEL SECURITY;  -- ONLY after G2 + tenant_id column added + backfilled

-- 2. Policies (USING + WITH CHECK)
DO $$
DECLARE t TEXT;
BEGIN
  FOREACH t IN ARRAY ARRAY['calls','visitors','chat_messages','surveys','call_events','op_events','callbacks']
  LOOP
    EXECUTE format('
      DROP POLICY IF EXISTS tenant_isolation ON %I;
      CREATE POLICY tenant_isolation ON %I
        USING (tenant_id = current_setting(''app.tenant_id'')::int)
        WITH CHECK (tenant_id = current_setting(''app.tenant_id'')::int);
    ', t, t);
  END LOOP;
END
$$;

-- user_groups policy added only after G2 resolution + tenant_id column exists.

-- 3. App role must not bypass RLS
ALTER ROLE callcenter NOBYPASSRLS;

-- 4. Verify
SELECT relname, relrowsecurity FROM pg_class
WHERE relname IN ('calls','visitors','chat_messages','surveys','call_events','op_events','callbacks')
ORDER BY relname;
```

**`users` table (GAP-4):** Confirm whether `users` has `tenant_id`. If tenant-scoped → add to RLS DDL here. If not tenant-scoped → document by design, do not add RLS. UNKNOWN — server access required.

---

## 5. `user_groups` resolution (PO decision G2)

| Option | Action | Pros | Cons |
|---|---|---|---|
| **A. Add `tenant_id`** (recommended) | Add column, backfill from joined calls/users, enable RLS + policy | Full DB-level isolation | Schema migration; backfill needed |
| **B. Drop RLS, keep FKs** | `ALTER TABLE user_groups DISABLE ROW LEVEL SECURITY;` (or DROP ENABLE) | No schema change; no vacuous policy | No DB-level isolation on this table; relies on FKs only |

**Recommendation:** Option A if `user_groups` links tenant-scoped entities (calls/users). Option B if it's purely a reference/join table with no tenant-sensitive data. PO decides G2 before W2 DDL window.

---

## 6. Rollback

```sql
DROP POLICY IF EXISTS tenant_isolation ON calls;
-- ... repeat for each table ...
ALTER TABLE calls DISABLE ROW LEVEL SECURITY; -- ...
-- ... repeat ...
ALTER ROLE callcenter BYPASSRLS;
```

App-level `qTenant(tid)` scoping remains as sole enforcement after rollback.

---

## 7. Verification tests (W2 exit criteria)

| Test | Expected |
|---|---|
| `SET app.tenant_id = 1; SELECT * FROM calls WHERE tenant_id = 2;` | 0 rows |
| `SET app.tenant_id = 1; INSERT INTO calls (tenant_id=2, ...) ` | rejected by WITH CHECK |
| `SET app.tenant_id = NULL; SELECT * FROM calls;` | 0 rows (fail-closed read) |
| `SET app.tenant_id = 1; SELECT * FROM user_groups;` | per G2 decision (0 rows if RLS + no tenant_id; rows if resolved) |
| Cross-tenant INSERT into each RLS table | rejected |

---

## 8. Open unknowns (server-dependent)

| # | Unknown |
|---|---|
| U-1 | Table owners — confirm all `postgres` |
| U-2 | Grants on RLS tables for `callcenter` |
| U-3 | Connection pool mode (transaction vs session) — context leak risk |
| U-4 | `users` table `tenant_id` presence |
| U-5 | `lib/db.js` does not SET `app.tenant_id` — confirm on live source |

---

**Awaiting PO approval (G2) before W2 DDL execution. No implementation without server access.**
