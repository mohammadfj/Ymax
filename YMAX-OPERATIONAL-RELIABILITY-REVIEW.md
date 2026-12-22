# YMAX-OPERATIONAL-RELIABILITY-REVIEW
Date 2026-12-21. All crontab/watchdog/backup facts OBSERVED via `crontab -l`, `ls`, `journalctl` on host.

## 1. PostgreSQL auto-backup (prod 5432)
- Cron 3:30: `pg_dump -h 127.0.0.1 -U callcenter -d callcenter > /root/backups/auto-db-$(date +\%F).sql 2>/dev/null` (exact crontab line, OBSERVED).
- **BROKEN since G2 (2026-12-19):** FORCE RLS blocks owner-dump ⇒ rc=1, partial 23,553 B file; `2>/dev/null` hides the error. Prune 4:45 (`-size -10k -delete`) does NOT remove it (10k threshold ≈ 10,240 B < 23,553 B) — CORRECTED 2026-12-22. The partial **survives** and masquerades as a current backup.
- Last **complete** auto-dump: `auto-db-2026-12-19.sql` (57,401 B). OBSERVED 2026-12-22: Dec 21 partial retained; host rebooted Dec 22 08:06 so no Dec 22 run → **no usable full prod backup for 3 days and counting**.
- Retention: 14 days (`-mtime +14 -delete`), only on files ≥10k.
- **Restore verification: none on record.** No pg_restore test in any doc (OBSERVED absence in DATABASE-RECOVERY-READINESS.md, pre-G2).
- Fix (PO approval): switch to `-U postgres` + remove `2>/dev/null` + log rc. See RLS-FINAL-VERIFICATION §6.

## 2. MariaDB mirror
- Role: **read-only analytics/reporting mirror** (DOCUMENTED MARIADB-ROLE-AND-RECOVERY-DECISION.md). NOT a DR system, NOT a failover — successful nightly sync does not imply recoverability (per PO instruction, clarified here).
- Cron 2:00 `pg2mariadb_sync.sh` → `/var/log/pg2mariadb.log`. OBSERVED: runs as `-U postgres` dump, last OK 2026-12-20 07:23, re-run 2026-12-21 rc=0.
- Staleness alert: hourly `/root/cc-cron-lastok-check.sh` vs `/var/lib/pg2mariadb.lastok`, 24h threshold → `/var/log/lastok-alert.log`. OBSERVED working (alerts fired 2026-12-06 and 2026-12-19, recovered by re-sync).
- G11 (MariaDB 10.x clarification) still open — version mismatch doc task only.

## 3. Watchdog (G4, executed)
- Cron `*/5` `/root/cc-app-watchdog.sh` (OBSERVED script): /health on **3006 only** ⇒ if prod app down AND 0 active channels → `docker restart callcenter-web-app-1`; else DEFERRED. Structured log `/var/log/cc-cron-watchdog.log`, last 3 entries `result=healthy exit=0`.
- **Gaps (OBSERVED):**
  - Staging 3007/turn/pbx: **no watchdog** at all.
  - Restart-loop protection: none — if app crash-loops, watchdog restarts every 5 min forever (no backoff, no disable-after-N). INFERRED risk: restart loop during bad deploy.
  - PBX/TURN/nginx containers: rely on `restart: unless-stopped` (compose, OBSERVED) — no health-check restart beyond Docker's.
  - Alert delivery: watchdog results are log-lines only; no external alerting channel (OBSERVED). G4 "alert sink U-21" = the open item for this.

## 4. Cron inventory (exact, OBSERVED `crontab -l` 2026-12-21 — not simplified; this is the verbatim root crontab)
| schedule | job |
|---|---|
| `30 3 * * *` | pg_dump callcenter → auto-db-$(date +%F)  **BROKEN (rc=1)** |
| `45 3 * * *` | prune auto-db (<10k + >14d) |
| `0 4 * * *` | recordings 90d prune (docker exec find) |
| `*/5 * * * *` | cc-app-watchdog.sh |
| `*/1 * * * *` | prod `.reload-pending` → pbx_reload.sh |
| `0 2 * * *` | pg2mariadb_sync.sh |
| `0 * * * *` | cc-cron-lastok-check.sh |
| `*/1 * * * *` | staging `.reload-pending` → pbx_reload_stg.sh |
- No `.reload-pending` markers present (prod+staging, OBSERVED).

## 5. Service autostart after reboot
- Prod PG16: systemd `postgresql-16`, active. (OBSERVED earlier; re-verify after each host reboot — host has rebooted ~weekly.)
- Staging PG16: `pgsql16-stg` enabled; **boot auto-start OBSERVED on 2026-12-20 05:29 boot** (active since 05:55, ~26 min racy delay, stale-pid warning in journal). See STAGING-READINESS-AND-RECOVERY §2-3.
- Docker: containers `restart: unless-stopped` (OBSERVED compose) ⇒ come back on host reboot.
- **Operational risk (PO-stated):** repeated host reboobs (uptime 1 day at check; prior observations 47 min, 12 min). Reboot → verify order: PG prod, PG staging, app containers, watchdog health.

## 6. Leftover container `infallible_archimedes`
- OBSERVED: project `callcenter-web` service `app`, exited rc=4 ~4 wks, **no mounts/ports/links, empty Mounts[]** — a superseded app container from an older compose stack (current one is `callcenter-web-app-1`, also service `app` of project `callcenter-web`).
- Per rule: **do NOT delete** until PO confirms origin intent (INFERRED: old deploy, safe to remove, but unverified).

## 7. Reliability decision items
1. **Backup broken = top operational blocker** (data-loss exposure daily).
2. Staging has no watchdog/crash recovery.
3. No restore-verification anywhere.
4. Watchdog has no restart-loop backoff.
5. pgsql16-stg boot-ordering + stale-pid race (26 min delay).
6. Reboot recurrence is the root operational risk; add a post-reboot health script that checks: PG 5432/5433, 8 containers, /health 3006+3007, watchdog log, mirror lastok age — alert if any fail.

## What user must re-verify
- Whether any manual/older full dump exists beyond `/root/backups/auto-db-*` (UNKNOWN).
- Reboot frequency root cause (unknown — host rebooting ~weekly; investigate cause).
- Confirm `infallible_archimedes` is disposable before any cleanup (deferred per rules).
