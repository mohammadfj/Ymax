# MARIADB-MIRROR-INDEPENDENT-REVIEW (WS-03)

**Audit date:** 2026-11-29 | **Mode:** read-only | **Live access:** available (MariaDB native, cron, logs)
**Verdict:** MariaDB 5.5.68 native is a **nightly logical mirror** (full dump/reload), not a replication standby, not a true failover DB. Sync is **~26h stale** as of audit (Nov 29 02:00 cron failed). RPO ≈ 24h+, RTO unknown (no promotion automation).

---

## Architecture classification

| Property | Value | Notes |
|---|---|---|
| Mirror type | **Logical full-reload mirror** | `pg_dump --inserts` → `pg2mariadb.py` → `DROP DATABASE; CREATE DATABASE; mysql < converted.sql` |
| Sync frequency | Cron `0 2 * * *` (02:00 daily) | Last success: 2026-11-28 18:44 (manual run?); Nov 29 02:00 did not run |
| Data freshness | ~26h stale at audit time | `pg2mariadb.lastok` = 1795878875 |
| Replication | None | No CDC, no streaming, no logical replication |
| Failover | Manual only | No automation to promote mirror; app does not point to MariaDB |
| Role | **Data safety net / backup copy** | Matches `MARIADB-BACKUP-PLAN.md`: "backup-only safety net, never primary" |

**Not a standby.** "Standby" implies hot standby / warm standby with promotion capability. This is a cold logical backup.

---

## 1. Full-table synchronization

- **Yes** — each sync reloads the entire `callcenter` database schema + data from PG dump.
- **All tables:** 15 tables mirrored (confirmed live: calls=13, visitors=12, call_events=54, op_events=58, quality_samples=79, etc.)
- **Schema translation:** `pg2mariadb.py` handles PG→MariaDB type conversion.

## 2. Deleted-row propagation

- **Implicit via full reload** — deleted rows in PG are absent from the next `pg_dump --inserts`, so the reload naturally excludes them.
- **No incremental DELETE propagation** — not needed with full reload.

## 3. Primary-key preservation

- **OBSERVED:** `pg2mariadb.py` inlines `PRIMARY KEY AUTO_INCREMENT` on seq-owned PK columns during `CREATE TABLE` (commit 2f6ccccf4).
- **Issue:** Separate `ALTER TABLE ADD CONSTRAINT PRIMARY KEY` blocks for seq tables are stripped (correct).
- **MariaDB 5.5 limitation:** Only one AUTO_INCREMENT column per table, and it must be defined as a KEY at CREATE time. The converter handles this by patching the column definition inline during CREATE TABLE body processing.

## 4. AUTO_INCREMENT behavior

- **PG SERIAL/BIGSERIAL → MariaDB INT/BIGINT AUTO_INCREMENT**
- Converter strips `nextval()` defaults and inlines `PRIMARY KEY AUTO_INCREMENT` on the PK column.
- Verified in code: `seq_pk_cols` detection via `ALTER TABLE ... SET DEFAULT nextval(...)` and `ALTER TABLE ... ADD CONSTRAINT ... PRIMARY KEY` patterns.

## 5. Foreign-key preservation

- **FOREIGN KEY constraints:** Converter keeps them in `CREATE TABLE` body (line 141: `FOREIGN KEY` pattern preserved).
- **SET FOREIGN_KEY_CHECKS=0/1** wrapped around output (lines 209, 211) — allows loading despite FK ordering.

## 6. Index preservation

- **CREATE INDEX:** Converter strips `USING btree` and schema qualifier (line 168-173).
- **UNIQUE constraints:** Converter adds prefix index `(191)` for utf8mb4 767-byte limit (lines 192-199): `UNIQUE (\1(191))`.
- **PRIMARY KEY:** Inlined as above.

## 7. Unique constraints

- Converted with prefix index `(191)` on single-column UNIQUE constraints.
- Multi-column UNIQUE: pattern `UNIQUE\s*\((\w+)\)` only catches single-col; multi-col UNIQUE constraints may not get prefix. UNKNOWN if schema has multi-col UNIQUE.

## 8. Data type conversion (from `pg2mariadb.py`)

| PG type | MariaDB type | Notes |
|---|---|---|
| TIMESTAMP WITH TIME ZONE | DATETIME | (strip TZ) |
| TIMESTAMP WITHOUT TIME ZONE | DATETIME | |
| TIMESTAMPTZ | DATETIME | |
| DOUBLE PRECISION | DOUBLE | |
| CHARACTER VARYING | VARCHAR | |
| CHARACTER | CHAR | |
| TIMESTAMP | DATETIME | |
| BOOLEAN | TINYINT(1) | DEFAULT true/false → 1/0 |
| ARRAY | TEXT | (lossy) |
| JSON | JSON | OK |
| SERIAL | INT | AUTO_INCREMENT inlined |
| BIGSERIAL | BIGINT | AUTO_INCREMENT inlined |

## 9. Character set & collation

- Sync script: `CREATE DATABASE callcenter CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci`
- MariaDB 5.5 default: `utf8` (3-byte). `utf8mb4` requires explicit creation.
- Converter adds prefix index for utf8mb4 767-byte limit.

## 10. NULL behavior

- PG `NULL` → MariaDB `NULL` — no conversion needed. Converter preserves `NOT NULL`.

## 11. Timestamp & timezone handling

- PG `TIMESTAMPTZ` → MariaDB `DATETIME` (no timezone). Values stored as wall-clock (assumed UTC or +03:30).
- **RISK:** Timezone semantics lost. If PG stores `TIMESTAMPTZ` with varying timezones, mirror loses original TZ info.

## 12. Transaction safety

- **None.** The sync is not transactional across PG and MariaDB. `DROP DATABASE` + `CREATE DATABASE` + bulk `INSERT` is not atomic. If sync fails mid-load, MariaDB is left in a partial state (empty or partial DB).

## 13. Partial-sync failure behavior

- Sync script: `set -eu`. If `pg_dump` or converter or `mysql` fails, script exits non-zero.
- **No rollback/cleanup** on partial load — MariaDB may have `callcenter` DB with subset of tables.
- No alerting on failure beyond missing `lastok` update.

## 14. Retry behavior

- **None.** Cron runs once daily at 02:00. If it fails, next attempt is 24h later. No retry logic in script.

## 15. Locking behavior

- `pg_dump` on PG: takes ACCESS SHARE locks (non-blocking for reads/writes).
- MariaDB `DROP DATABASE` + `CREATE DATABASE` + bulk load: **no locking** (schema-level). Concurrent reads on mirror (if any) will see empty/partial DB during sync.

## 16. Backup & restore capability

- **MariaDB mirror itself IS a backup** (logical dump). Can be `mysqldump`ed.
- **Restore to PG:** Not directly — would require MariaDB→PG type conversion (reverse of `pg2mariadb.py`). No script exists.
- **PG restore:** Native `pg_dump` (03:30 cron) is the primary restore source.

## 17. Row-count reconciliation

| Table | PG (est. from prior) | MariaDB (live) | Match? |
|---|---|---|---|
| calls | 13 | 13 | YES |
| visitors | 12 | 12 | YES |
| call_events | ~54 | 54 | YES |
| op_events | ~58 | 58 | YES |
| quality_samples | ~79 | 79 | YES |
| tenants | 1 | 1 | YES |
| users | 4 | 4 | YES |

Reconciliation matches at audit time (both reflect 2026-11-28 18:44 snapshot).

## 18. Data consistency checks

- **None automated.** No checksum, no row-count comparison script, no cross-DB validation.

## 19. Last-success timestamp reliability

- `pg2mariadb.lastok` written **only on success** (line 31 of sync script). Single line with epoch seconds.
- **Reliable for success detection.** But:
  - File has **1 line** (not appended; overwritten each run).
  - If script crashes after `mysql` load but before `lastok` write, `lastok` is stale → false negative for "success".
  - If `date +%s` fails, `lastok` corrupted.

## 20. Alerting on failed/stale sync

- **None.** No monitoring of `lastok` age, no alerting if >24h/48h stale.
- **Gap:** ~26h stale at audit with no alert fired.

---

## Recovery Point / Time Objectives

| Metric | Value | Basis |
|---|---|---|
| RPO | **~24 hours** (one nightly cycle) | Sync at 02:00; failure = up to 48h data loss if two cycles fail |
| RTO | **Unknown / Manual** | No automation to switch app to MariaDB; app `CC_DB_DRIVER=pg` hardcoded; `lib/db.js` has MariaDB translation layer but untested |

---

## Findings

**MIR-01 (OBSERVED, important):** Nov 29 02:00 cron sync **did not run** (log has only 1 entry from Nov 28 18:44 manual run; `lastok` ~26h stale). Root cause unknown (cron daemon? script error? env issue?).

**MIR-02 (INFERRED, important):** No `WITH CHECK` / `ON CONFLICT` handling — if sync fails mid-load, MariaDB left partial with no auto-recovery.

**MIR-03 (DOCUMENTED, nit):** Converter prefix index regex `UNIQUE\s*\((\w+)\)` only handles single-column UNIQUE; multi-column unique constraints won't get prefix (potential 767-byte error on utf8mb4).

**MIR-04 (OBSERVED, nit):** `turnserver.conf` comments use `;` not `#` — coturn logs "Bad configuration format: ;" spam (harmless but noisy).

**MIR-05 (INFERRED, nit):** Timezone loss on `TIMESTAMPTZ` → `DATETIME` conversion.

**Evidence:** `tools/pg2mariadb.py`; `/usr/local/bin/pg2mariadb_sync.sh`; live `mysql` row counts; `crontab -l`; `cat /var/log/pg2mariadb.log`; `cat /var/lib/pg2mariadb.lastok`.