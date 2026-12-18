# WATCHDOG-AND-CRON-SAFETY-REVIEW (WS-07)

**Audit date:** 2026-11-29 | **Mode:** read-only | **Live access:** available (crontab, scripts, logs)
**Verdict:** Three cron jobs + MariaDB sync cron. Watchdog restarts app container on health failure **without gating on active calls**. PBX reload watcher runs every minute **ungated**. Recording cleanup at 04:00. MariaDB sync at 02:00 failed Nov 29. No alerting on any failure.

---

## 1. Cron jobs (live, from `crontab -l`)

| Schedule | Command | Purpose | Gated on active calls? |
|---|---|---|---|
| `30 3 * * *` | `pg_dump ... > /root/backups/auto-db-$(date +%F).sql` | Nightly PG backup (14-day retention) | N/A (read-only) |
| `45 3 * * *` | `find ... -size -10k -delete; find ... -mtime +14 -delete` | Cleanup small/old PG dumps | N/A |
| `0 4 * * *` | `docker exec callcenter-web-app-1 find /var/lib/callcenter/recordings -name "*.wav" -mtime +90 -delete` | Recording cleanup (>90d) | N/A (file-level) |
| `*/5 * * * *` | `S=$(curl -s -m 5 http://127.0.0.1:3006/health ...); [ "$S" = "0" ] && docker restart callcenter-web-app-1` | **App health watchdog** | **NO** — restarts regardless of active calls |
| `*/1 * * * *` | `[ -f /opt/callcenter-web/pbx-spool.gen/.reload-pending ] && /opt/callcenter-web/pbx_reload.sh` | PBX config reload watcher | **NO** — reloads regardless of active calls |
| `0 2 * * *` | `/usr/local/bin/pg2mariadb_sync.sh >> /var/log/pg2mariadb.log 2>&1` | MariaDB nightly mirror sync | N/A (background) |

## 2. Watchdog analysis

- **Trigger:** `/health` endpoint returns non-OK (any non-200 or body != `{"status":"ok"}`) for a single 5-min cycle.
- **Action:** `docker restart callcenter-web-app-1` — hard container restart.
- **Impact:**
  - Cuts all Socket.IO connections (operators, admin, widget).
  - Terminates any in-flight HTTP requests.
  - May interrupt active call signaling (SIP is separate in Asterisk container, but app-side call control disrupted).
- **Retry behavior:** Runs every 5 min. If health remains down, restarts again (restart loop possible).
- **Logging:** stdout/stderr to cron mail (not captured); no structured log file observed.
- **Alerting:** None.

**Finding WD-01 (OBSERVED, important):** Watchdog restarts app **without checking for active calls**. Constraint: "Restart only at 0 active calls" (AGENT-PROTOCOL #3). Violation if active calls exist.

## 3. PBX reload watcher analysis

- **Trigger:** File `/opt/callcenter-web/pbx-spool.gen/.reload-pending` exists.
- **Action:** Runs `pbx_reload.sh` (Asterisk `core reload` / `pjsip reload` / `dialplan reload`).
- **Frequency:** Checked every minute.
- **Impact:** Asterisk reloads can briefly disrupt media/RTP for active calls.
- **Gating:** None observed in `pbx_reload.sh` content (not read in this audit).
- **Logging:** `>> /var/log/cc-pbx-reload.log`.

**Finding WD-02 (INFERRED, medium):** PBX reload not gated on active-call state. Reload during active call may cause media glitch.

## 4. Recording cleanup

- Runs 04:00 daily; deletes `.wav` > 90 days from app volume.
- Safe (read-only on recording files); no impact on live service.

## 5. MariaDB sync

- Runs 02:00 daily.
- **Nov 29 02:00 did not run** (log has 1 entry from Nov 28 18:44 manual run).
- **No alerting** on failure/miss.
- **No retry** — next attempt 24h later.
- **Finding WD-03 (OBSERVED, important):** Sync missed, stale >24h, no alert.

## 6. PG backup (03:30)

- Runs and retains 14 daily dumps.
- Auto-deletes <10KB dumps (corruption guard).
- Last observed: `auto-db-2026-11-29.sql` present (50KB).

## 7. Missing safety gates

| Automation | Required gate | Status |
|---|---|---|
| App watchdog restart | `core show channels` = 0 active | MISSING |
| PBX reload | `core show channels` = 0 active | MISSING |
| MariaDB sync failure alert | `lastok` age > 24h → alert | MISSING |
| Cron failure capture | Structured log + alerting | MISSING |

## 8. Findings

**WD-01 (OBSERVED, important):** App health watchdog restarts container without verifying 0 active calls. Violates operational constraint.

**WD-02 (INFERRED, medium):** PBX reload watcher runs every minute ungated. May disrupt media.

**WD-03 (OBSERVED, important):** MariaDB nightly sync missed (Nov 29 02:00), `lastok` ~26h stale, no alerting.

**WD-04 (DOCUMENTED, nit):** No structured cron logging/alerting for any job.

**Evidence:** `crontab -l`; `/root/cc-cron`; `/var/log/pg2mariadb.log`; `/var/lib/pg2mariadb.lastok`; `BACKUP-AND-ROLLBACK-REVIEW.md`.