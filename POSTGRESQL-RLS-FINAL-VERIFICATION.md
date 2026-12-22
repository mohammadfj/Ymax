# POSTGRESQL-RLS-FINAL-VERIFICATION
Verification date 2026-12-21. All DB facts OBSERVED via `psql -U postgres` on 127.0.0.1:5432 unless noted.

## 1. Table-by-table RLS matrix (prod `callcenter`, schema public)

| table | RLS | FORCE RLS | owner | policy |
|---|---|---|---|---|
| callbacks | t | **t** | callcenter | tenant_isolation (`*`, USING tenant_id=app_tenant_id()) |
| call_events | t | **t** | callcenter | tenant_isolation (`*`) |
| calls | t | **t** | callcenter | tenant_isolation (`*`) |
| chat_messages | t | **t** | callcenter | tenant_isolation (`*`) |
| op_events | t | **t** | callcenter | tenant_isolation (`*`) |
| surveys | t | **t** | callcenter | tenant_isolation (`*`) |
| user_groups | t | **t** | callcenter | tenant_isolation (`*`) |
| visitors | t | **t** | callcenter | tenant_isolation (`*`) |
| quality_samples | t | **f** | callcenter | tenant_isolation (defined but NOT forced → owner-exempt) |
| call_rules | f | f | callcenter | none |
| features | f | f | callcenter | none |
| groups | f | f | callcenter | none |
| migrations | f | f | callcenter | none |
| settings | f | f | callcenter | none |
| tenants | f | f | callcenter | none |
| users | f | f | callcenter | none |

Policy predicate (OBSERVED decompiled): `tenant_id = app_tenant_id()` where
`app_tenant_id() = CASE WHEN COALESCE(current_setting('app.tenant_id',true),'')='' THEN 0 ELSE current_setting('app.tenant_id')::int END`
→ empty GUC ⇒ `tenant_id = 0` ⇒ **zero rows** (fail-closed for app role, no bypass).

**Gap (OBSERVED):** `quality_samples` is RLS-on but not FORCE → the owner role `callcenter` (table owner, no BYPASSRLS) is exempt on that table. Low severity (quality samples, not core call/identity data) but inconsistent with the G2 "8 tables forced" design intent.

No `sip_accounts` table exists; SIP creds = `users.sip_secret` (migration 005).

## 2. Roles

| role | superuser | BYPASSRLS | login | use |
|---|---|---|---|---|
| postgres | t | t | t | migrations, `pg_dump` (superuser ⇒ full dump, RLS bypassed) |
| callcenter | f | f | t | **production application role** (OBSERVED app env CC_DB_USER=callcenter; all 6 idle pool conns run as callcenter) |

- App role owns ALL tables ⇒ **owner-dump is blocked on every FORCE-RLS table** (PG16: FORCE RLS applies to owner too).
- Migrations: run as `postgres` (app bootstrap + `run-migrations.js` uses CC_DB_* = callcenter; G2 DDL was applied by postgres — DOCUMENTED in GATE-G2 record).

## 3. Tenant context & pooling (OBSERVED, `app/lib/db.js`)
- `qTenant` (line ~739): dedicated `pool.connect()` → `SET app.tenant_id=<tid>` → query → `finally { SET app.tenant_id='' ; release }`.
- `qSys` (~914): same pattern.
- `app.tenant_id` is a **custom GUC, session-scoped**; `SET` (not SET LOCAL) + reset-on-release is safe for pooling as long as the reset always runs — it is in `finally`, including error paths.
- Residual risk (INFERRED, low): if the reset query itself throws, `.catch(()=>{})` swallows it and the pooled connection could return with stale tenant context → cross-tenant leak. No observed incident. Hardening: `RESET app.tenant_id` in catch or `pool.on('connect')` preflight. Not changed.
- ponytail comment in code: upgrade path = BEGIN + SET LOCAL per transaction.

## 4. Negative tests OBSERVED 2026-12-21 (live prod DB, read-only SELECTs)
| scenario (role callcenter) | result |
|---|---|
| no GUC set | calls=0, visitors=0, user_groups=0 ✓ fail-closed |
| SET app.tenant_id=1 | calls=12 ✓ |
| SET app.tenant_id=2 | calls=1 ✓ (staging tenant row visible only under its context) |

Cross-tenant negative for SELECT: **available and passing (OBSERVED)**.
INSERT/UPDATE/DELETE negative tests: policy is `cmd=*` (covers all four) ⇒ protected at policy level (OBSERVED policy def), but **no executed cross-tenant write test recorded** in repo. `qTenant` enforces tenant scoping at the app layer regardless.

## 5. Backup / RLS compatibility (OBSERVED 2026-12-21)
| item | result |
|---|---|
| `pg_dump -U callcenter` | **rc=1**, fails on `COPY public.call_events` ("query would be affected by row-level security policy"). Output partial: 15 CREATE TABLE + 1 COPY block, 23,553 B |
| `/root/backups/auto-db-2026-12-19.sql` | 57,401 B, complete (1,580 lines, all COPY data) — last good dump, pre-G2-era |
| `/root/backups/auto-db-2026-12-21.sql` | 23,553 B **partial** but **survives** the 4:45 prune (prune deletes only files <10,240 B; 23,553 B > that ⇒ retained) → a partial that masquerades as a current backup; **prod has no usable full auto-backup since 2026-12-19**. Corrected 2026-12-22: earlier text wrongly said prune deletes it |
| `pg_dump -U postgres` | superuser bypasses RLS ⇒ complete dump (OBSERVED earlier; used by mirror cron 2:00 with `--clean` rewrite) |
| Restore verification | **NONE on record** (OBSERVED absence). DATABASE-RECOVERY-READINESS.md predates G2 |

## 6. Final architecture recommendation (no change made — PO approval required)
1. **Fix nightly backup NOW (blocking):** cron 3:30 → `pg_dump -h 127.0.0.1 -p 5432 -U postgres -d callcenter`, add rc check + log line (`>> /var/log/pg-backup.log 2>&1 || echo BACKUP-FAIL`), keep prune only deleting files ≥100k so partials are never mistaken for ok. Read-only on source; writes host FS ⇒ PO execution approval needed.
2. **Restore verification:** monthly `pg_restore`/`psql` into scratch DB + row-count diff (add to cron or manual runbook).
3. **Close the `quality_samples` gap:** `ALTER TABLE quality_samples FORCE ROW LEVEL SECURITY` (G2-consistent) — or document the exemption intentionally. DDL change ⇒ PO approval.
4. **Pooling hardening (low priority):** `RESET app.tenant_id` on reset-failure path.
5. Keep app role = `callcenter` (non-super, no bypassrls) — correct.

## 7. Remaining blockers
- B1: broken nightly backup (data-loss risk, silent).
- B2: no restore-verification evidence.
- B3: quality_samples not forced (minor).
- B4: no executed cross-tenant WRITE negative test recorded.
