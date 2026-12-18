# MARIADB-ROLE-AND-RECOVERY-DECISION.md
# MariaDB Mirror — Role Decision & Recovery Position (YMax)

**Status:** PROPOSED — decision record  
**Date:** 2026-12-18  
**Mode:** PLAN/READ-ONLY. No MariaDB changes without PO approval + server access.  
**Server:** 192.168.250.42 UNREACHABLE since ~2026-12-01.

---

## 1. Role decision: MariaDB is a LOGICAL MIRROR / BACKUP-ONLY safety net — NOT a standby

**Decision:** Do NOT classify MariaDB 5.5.68 as a standby, warm or hot. Do NOT fail over the app to MariaDB without explicit PO sign-off + full rollback test.

**Basis (OBSERVED / INFERRED):**
- Sync type: full logical reload — `pg_dump --inserts` → `pg2mariadb.py` → `DROP DATABASE; CREATE DATABASE; mysql < converted.sql` (MARIADB-MIRROR-INDEPENDENT-REVIEW.md §Architecture).
- Not replication: no CDC, no streaming, no logical replication link.
- Failover: manual only, no promotion automation.
- App integration: `CC_DB_DRIVER=pg` hardcoded; MariaDB not in app read/write path. `lib/db.js` has a MariaDB translation layer — UNVERIFIED, not in production.
- RPO: ~24h (one nightly cycle); up to 48h if two consecutive cycles fail.
- RTO: unknown / manual.
- Sync status: Nov 29 02:00 sync did not run; `pg2mariadb.lastok` ~26h stale at audit (MIR-01, OBSERVED).

**Never describe as "standby" in any doc or communication.**

---

## 2. Recovery position

| Scenario | Ready? | Basis |
|---|---|---|
| PG data loss → restore from `pg_dump` | YES | Restore test performed 2026-11-28 (R9 RESOLVED); nightly dumps 14-day retention |
| PG outage → read-only from MariaDB | PARTIAL | Manual, untested app path (`lib/db.js` MariaDB layer unverified) |
| PG outage → full failover to MariaDB | NO | No automation; unverified; requires PO sign-off + rollback test |
| MariaDB mirror stale (>24h) | YES at audit (26h) | Acceptable for cold backup; fix cron + alerting (W2) |
| MariaDB mirror corrupt | UNKNOWN | No checksum/consistency check |

Nightly PG `pg_dump` (03:30, 14-day retention) is the PRIMARY restore source. MariaDB mirror is a secondary cold copy.

---

## 3. Required fixes (W2)

| Item | Action | Owner |
|---|---|---|
| MIR-01 | Diagnose Nov 29 02:00 sync non-execution (cron daemon, script error, env); verify 02:00 cron runs | W2 |
| pg2mariadb RLS-skip regex | Commit pending fix (line 103 incomplete alternation) | W2 |
| lastok staleness alert | Alert when `pg2mariadb.lastok` age > 24h | W2 |
| Cron failure capture | Structured logging + alert for all cron jobs | W3 |
| Cross-DB consistency check | Row counts + checksum after sync (parity check) | W5 (after tenant-2 creation) |

---

## 4. MariaDB 5.5 → 10.x upgrade (W7, dedicated window)

**Decision:** Upgrade eventually (5.5 EOL, no security patches). Short-term acceptable as backup-only.

**Prerequisites (G11):**
- Image sourcing decision: air-gapped tarball vs private registry vs native host install (Docker Hub/mirror.gcr.io 403 due sanctions).
- Scratch-copy validation first: row counts + checksums vs 5.5 mirror.
- pg2mariadb 10.x dialect pass.

**Window:** W7 — dedicated window, NOT co-scheduled with W6 (multi-tenant activation) or W8 (OS migration).

---

## 5. Open unknowns (server-dependent)

| # | Unknown |
|---|---|
| U-3 | pg2mariadb RLS-skip fix confirmed against `/var/log/pg2mariadb.log` |
| U-9 | Container/DB status after 17-day outage |
| U-16 | `lib/db.js` MariaDB translation layer — unverified, not in production path |

---

**Awaiting PO approval (G11 image sourcing; W7 window) and restored server access.**
