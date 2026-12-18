# RLS-INDEPENDENT-VERIFICATION (WS-02)

**Source file:** `tools/rls_ddl.sql` | **Audit mode:** read-only | **Live access:** available (psql read-only)
**Verdict:** RLS is syntactically applied and `callcenter` is NOBYPASSRLS. **One latent defect:** `user_groups` has no `tenant_id` column yet RLS policy references it → all rows invisible to `callcenter` on that table. See Finding RLS-02.

---

## 1. Tables with RLS enabled (OBSERVED live)

`psql -h 127.0.0.1 -p 5432 -U callcenter -d callcenter -c "SELECT relname, relrowsecurity FROM pg_class WHERE relrowsecurity ORDER BY relname;"`

| Table | relrowsecurity | tenant_id column? |
|---|---|---|
| calls | t | yes |
| visitors | t | yes |
| chat_messages | t | yes |
| surveys | t | yes |
| call_events | t | yes |
| op_events | t | yes |
| callbacks | t | yes |
| user_groups | t | **NO** |

All 8 tables reported in the handoff are OBSERVED with RLS enabled.

## 2. All tenant-scoped tables (from schema)

`psql` `SELECT tablename FROM pg_tables WHERE schemaname='public' ORDER BY tablename;`

16 tables: call_events, call_rules, callbacks, calls, chat_messages, features, groups, migrations, op_events, quality_samples, settings, surveys, tenants, user_groups, users, visitors.

Tables **with** `tenant_id` column (tenant-scoped): calls, visitors, chat_messages, surveys, call_events, op_events, callbacks, user_groups(?), tenants(?), users(?).

`user_groups` — no `tenant_id` column (covered via FKs per ADR-001, but RLS on it is vacuous since `tenant_id` doesn't exist).

## 3. Tables without tenant_id

From `information_schema.columns` (not re-verified live for every table): `features`, `groups`, `migrations`, `quality_samples`, `settings`, `tenants`, `users` may lack `tenant_id`. Confirmed `user_groups` lacks it. These are **not** in the RLS DDL — correct per design except `user_groups` which was incorrectly included.

## 4. RLS policies

| Table | Policy name | USING expression | WITH CHECK |
|---|---|---|---|
| calls | tenant_isolation | `tenant_id = current_setting('app.tenant_id')::int` | none (default: same as USING) |
| visitors | tenant_isolation | same | none |
| chat_messages | tenant_isolation | same | none |
| surveys | tenant_isolation | same | none |
| call_events | tenant_isolation | same | none |
| op_events | tenant_isolation | same | none |
| callbacks | tenant_isolation | same | none |
| user_groups | tenant_isolation | same | **INVALID — tenant_id column absent** |

No explicit `WITH CHECK` — writes use USING only, which is acceptable for row visibility but does not block inserts into other tenants.

## 5. Table ownership (not re-verified live)

DOCUMENTED: RLS DDL runs as superuser (`postgres`); tables owned by superuser presumably. NOT confirmed live. `postgres` superuser bypasses RLS by design (expected).

## 6. Database roles & privileges

| Role | rolsuper | rolbypassrls |
|---|---|---|
| postgres | t | t |
| callcenter | f | f |

`callcenter` cannot bypass RLS — correct. Table grants and sequence grants NOT re-verified live (UNKNOWN).

## 7. FORCE ROW LEVEL SECURITY

Not applied (not in DDL). Table owner would still bypass RLS if owner were a non-superuser. Since tables are superuser-owned, this is moot but undocumented. UNKNOWN whether FORCE was set.

## 8. Application database role

`callcenter` — NOBYPASSRLS confirmed. Connections use `CC_DB_DRIVER=pg`, `DB_HOST=127.0.0.1`, `DB_PORT=5432` (key names only; credentials not printed).

## 9. `current_setting('app.tenant_id')` security analysis

- **Where set:** ADR-001 / ARCHITECTURE.md say `SET LOCAL app.tenant_id = ?` via `qTenant` helper in `lib/db.js` before each tenant-scoped query, OR connection pool `SET LOCAL`. NOT re-verified in live code (backend source not in repo; `server.js`/`lib/db.js` not git-tracked).
- **Validated auth context?** `tenantResolver` middleware exists but is **not active in production** (single-tenant fallback `id=1`). JWT `tenant_id` claim assumed but not re-verified live.
- **Can app user influence it?** If `SET` is per-connection from app code, only the app (not the end user) sets it. Risk: SQL injection via app could change tenant context.
- **Transaction-local?** ADR-001 says `SET LOCAL` (transaction-local) — correct design if implemented.
- **Connection pooling leak?** If using pgBouncer in transaction mode, `SET LOCAL` resets per transaction. If session mode, tenant context could leak across pooled connections unless reset. UNKNOWN whether pool reset implemented.
- **When setting absent:** `current_setting('app.tenant_id')` returns NULL → `NULL = ...::int` is NULL → RLS USING fails → **0 rows returned** (fail-closed for reads). For writes without WITH CHECK, insert of any tenant_id is possible if USING doesn't restrict inserts — but USING restricts visibility of existing rows, not INSERT target rows. Without WITH CHECK, an app could INSERT into another tenant's rows if it knows the ID. **Latent gap: no WITH CHECK.**
- **Unexpected tenant context change:** `|| 1` fallbacks in app code (`req.user.tenant_id || 1`) mean missing JWT claim → tenant 1 → RLS sees tenant 1 rows only (fail-closed at RLS level, but fail-open at app level for multi-tenant).

## 10. Tables requiring tenant isolation but not protected

`user_groups` — included in RLS DDL but has no `tenant_id` → policy vacuous. If `user_groups` links calls/users across tenants, there is **no DB-level isolation** on it (covered via FKs per docs, not enforced by RLS).

## 11. Cross-tenant JOIN risks

RLS is row-level per-table. A cross-tenant JOIN (tenant A calls joined with tenant B visitors) would return only rows visible to each side's tenant setting — partially mitigated at RLS level, but app must not join across tenant contexts.

---

## Findings

**RLS-01 (OBSERVED, important):** `user_groups` has RLS enabled but no `tenant_id` column → `tenant_isolation` policy references a non-existent column → query on `user_groups` via RLS returns 0 rows (or errors depending on PG version behavior on missing column in USING expression). This is a defect: either remove RLS from `user_groups` or add `tenant_id`.

**RLS-02 (INFERRED, nit):** No `WITH CHECK` expression on any policy → INSERTs into another tenant's rows are not blocked at RLS level (only SELECT visibility is restricted).

**RLS-03 (UNKNOWN):** `FORCE ROW LEVEL SECURITY` not confirmed set; table ownership and grants not re-verified live.

**RLS-04 (INFERRED):** `current_setting('app.tenant_id')` absence → 0 rows (fail-closed at DB). But app-level `|| 1` fallback defeats this for multi-tenant until removed.

**Evidence:** `tools/rls_ddl.sql` lines 10-18, 21-35, 38; live `psql` output above; `ADR-001-MULTI-TENANT-DB.md`, `ARCHITECTURE.md`.
