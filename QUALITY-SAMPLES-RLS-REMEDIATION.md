# quality_samples RLS Gap — Remediation (PREPARED, NOT EXECUTED)

## 1. Finding (evidence-based)

**OBSERVED 2026-12-21** (live PG16 prod cluster, `POSTGRESQL-RLS-FINAL-VERIFICATION.md` matrix):

- 8 tenant tables are **FORCE** RLS: `calls, call_events, callbacks, chat_messages, op_events, surveys, visitors, user_groups`.
- `quality_samples`: `relrowsecurity = t` **but** `relforcerowsecurity = f`.
- Table owner = `callcenter` (the app role; superuser=f, BYPASSRLS=f).
- Policy `tenant_isolation` (permissive, cmd `*`, predicate `tenant_id = app_tenant_id()`).

**Gap:** FORCE RLS is what makes RLS apply **to the table owner too**. Without it, owner `callcenter` is exempt on `quality_samples` ⇒ as `callcenter` with **no** GUC set (or an empty GUC) the role sees **all tenants' quality samples**. All other 8 forced tables return 0 rows under the same condition (fail-closed, OBSERVED negative tests: no-GUC→0, t1→12, t2→1).

**CONFLICTING note (STALE doc):** `PROJECT-AGENT-HANDOFF.md:75` lists `quality_samples` among the "8 FORCE RLS" tables — that line is **wrong** (it conflates ENABLE + FORCE). `POSTGRESQL-RLS-FINAL-VERIFICATION.md` is the authoritative source.

**Repository evidence:** no migration SQL in-repo creates `quality_samples` (schema created live; `tools/rls_ddl.sql` predates FORCE adoption and omits quality_samples entirely). So the fix **must** be a new migration file.

## 2. Proposed migration

New file `migrations/006_quality_samples_force_rls.sql` (content prepared — see repo):

```sql
-- 006: close owner-exempt gap on quality_samples (aligns with G2 forced-RLS design)
-- Run as: superuser postgres against callcenter DB. NOT as callcenter.
ALTER TABLE quality_samples FORCE ROW LEVEL SECURITY;
-- Policy tenant_isolation already exists on this table (OBSERVED). Verify, don't recreate:
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies
                WHERE schemaname='public' AND tablename='quality_samples'
                  AND policyname='tenant_isolation') THEN
    RAISE EXCEPTION 'tenant_isolation policy missing on quality_samples — abort';
  END IF;
END $$;
```

**Rollback design (reversible, data-safe):** `ALTER TABLE quality_samples NO FORCE ROW LEVEL SECURITY;` + `DROP POLICY IF EXISTS tenant_isolation ON quality_samples;` (restores pre-006 state: RLS on, not forced, owner-exempt). No data loss — DDL only.

## 3. Cross-tenant negative tests to run at execution time (STAGING first, then prod, PO-approved)

```sql
-- as callcenter, pool connection WITHOUT GUC (simulates residual stale-tenant path):
SET app.tenant_id='';
SELECT count(*) FROM quality_samples;                 -- expected 0 (fail-closed) BEFORE fix: >0
-- tenant 1:
SET app.tenant_id='1'; SELECT count(*) FROM quality_samples;   -- expected = tenant1 rows only
-- tenant 2:
SET app.tenant_id='2'; SELECT count(*) FROM quality_samples;   -- expected = tenant2 rows only
-- owner-exempt regression check:
SET app.tenant_id='';
SELECT count(*) FROM quality_samples;                 -- must be 0 after fix (owner now forced)
```

**Owner vs app-role behavior (documented expectation):**
- `postgres` (superuser, bypassrls=t): sees all rows — unchanged by FORCE (BYPASSRLS beats FORCE). This is why `pg_dump -U postgres` stays complete.
- `callcenter` (owner, bypassrls=f): **after** FORCE, treated exactly like any RLS-subject role — GUC must be set for any visibility. This matches the 8 already-forced tables (OBSERVED negative tests).

## 4. Status

| layer | state |
|---|---|
| Migration file | **prepared** (repo) |
| Cross-tenant tests | **specified**, not executed |
| Database execution | **BLOCKED — requires PO approval + 0-active-calls window** (DDL + policy semantics; same gate as G2) |
| Staging rehearsal | recommended before prod |
