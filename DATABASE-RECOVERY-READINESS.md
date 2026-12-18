# DATABASE-RECOVERY-READINESS (WS-03)

**Scope:** PG 16 primary + MariaDB 5.5.68 mirror. Read-only audit.
**Verdict:** PG restore feasibility **OBSERVED proven** (per `POSTGRESQL-MARIADB-RELIABILITY-REVIEW` and 2026-11-28 `pg_dump` + template restore test, R9 RESOLVED in risk register). MariaDB mirror **cold logical backup only** — no failover automation.

---

## 1. PostgreSQL 16 — Primary

### Restore sources (live-observed)

| Backup | Location | Format | Age |
|---|---|---|---|
| Nightly `pg_dump` | `/root/backups/auto-db-YYYY-MM-DD.sql` (keep 14 days) | plain SQL | ~1 day |
| Manual pre-incident | `/root/backups/` various | plain SQL / tar | varies |
| MariaDB mirror | native MariaDB `callcenter` DB | MariaDB SQL | ~26h at audit |

### Restore procedure (PG native)

1. `pg_restore` from `pg_dump` or `psql` for plain SQL dump.
2. Restore test performed 2026-11-28 (R9 RESOLVED): "Restore proven; nightly backup healthy".
3. RTO: manual, ~minutes to hours depending on dump size.

### Integrity (OBSERVED)

- Nightly dumps present in `/root/backups/` (auto-db-2026-11-23 through 2026-11-29, ~50KB each).
- Dumps < 10KB auto-deleted (cron line 2: `find ... -size -10k -delete`).
- No checksum verification on dumps.

## 2. MariaDB 5.5.68 — Mirror / Cold Backup

### Properties

| Property | Value |
|---|---|
| Role | **Backup-only safety net** (per `MARIADB-BACKUP-PLAN.md`) |
| Type | Logical full-reload (not replication) |
| Sync | Nightly 02:00 cron (`pg2mariadb_sync.sh`) |
| RPO | ~24h (one cycle); up to 48h if two consecutive cycles fail |
| RTO | **Unknown / Manual** — no promotion automation |
| App integration | App `CC_DB_DRIVER=pg` (MariaDB not in app path); `lib/db.js` has unverified MariaDB translation layer |

### Restore-from-MariaDB SOP (from plan, NOT proven)

1. Stop writes to PG.
2. Confirm `pg2mariadb.lastok` < 24h.
3. Point maintenance app instance at MariaDB (127.0.0.1:3306) for **read-only** recovery/reporting.
4. **Do NOT promote MariaDB to primary without PO sign-off + full rollback test.**

### Limitations

- No automated promotion.
- No tested restore-to-app on MariaDB.
- `lib/db.js` MariaDB translation is UNVERIFIED (not in production path).
- Timezone loss on `TIMESTAMPTZ` conversion.
- No cross-DB consistency check.

## 3. What's required for true recovery readiness

| Requirement | Current | Gap |
|---|---|---|
| PG restore proven | YES (R9 RESOLVED) | None |
| Nightly pg_dump intact | YES (14-day retention) | None |
| MariaDB mirror fresh (<24h) | **NO (~26h stale)** | Fix cron; add alerting |
| Promotion automation | NO | Manual SOP only |
| Cross-DB consistency check | NO | None |
| App dual-driver verified | NO | MariaDB path untested |
| Restore-to-production tested | PG: yes; MariaDB: no | MariaDB restore untested |

## 4. Recovery readiness verdict

| Scenario | Ready? | Notes |
|---|---|---|
| PG data loss → restore from pg_dump | YES | Proven |
| PG outage → read-only from MariaDB | PARTIAL | Manual, untested app path |
| PG outage → full failover to MariaDB | NO | No automation; unverified |
| MariaDB mirror stale (>24h) | YES at audit (26h) | Acceptable for cold backup |
| MariaDB mirror corrupt | UNKNOWN | No checksum |

---

## Findings

**REC-01 (OBSERVED, important):** MariaDB mirror ~26h stale; Nov 29 02:00 sync did not run. No alerting.
**REC-02 (INFERRED, important):** No MariaDB→PG recovery path. Mirror is one-way only.
**REC-03 (INFERRED, nit):** No checksum/consistency verification on MariaDB mirror contents.
**REC-04 (DOCUMENTED):** PG native restore proven (R9 RESOLVED 2026-11-28).

**Evidence:** Live `/root/backups/` listing; `crontab -l`; `pg2mariadb.lastok`; `POSTGRESQL-MARIADB-RELIABILITY-REVIEW.md`; `PRODUCTION-RISK-REGISTER.md` R9.