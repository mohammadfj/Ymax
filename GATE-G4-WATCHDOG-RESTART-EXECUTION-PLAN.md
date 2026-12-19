# GATE G4 — Watchdog Container Restart Execution Plan (YMax)

**Status:** PARTIALLY EXECUTED 2026-12-19 (PO execution authorization via "هر کاری لازمه خودت انجام بده").  
**Server:** 192.168.250.42 reachable.  
**Reference:** [WATCHDOG-SAFE-EXECUTION-DESIGN.md](C:\Users\someBody\Desktop\voip-centos\WATCHDOG-SAFE-EXECUTION-DESIGN.md).

---

## EXECUTION RECORD (2026-12-19)

**Audit:** `pbx_reload.sh` already 0-calls gated. Gap: app-watchdog cron restarted app on health failure **without** call gate.

**Applied:**
1. `/root/cc-app-watchdog.sh` — health check → active-calls gate (`core show channels concise`) → restart only at 0 calls → post-restart health verify. Structured log `/var/log/cc-cron-watchdog.log` (`ts, job, result, active_calls, dur_s, exit`).
2. Crontab: `*/5` inline one-liner replaced with script call. Backup: `/tmp/crontab.bak-<ts>`.
3. Dry-run: `result=healthy exit=0` logged.

**Deliberately skipped (add when needed):** PBX-reload stuck-flag alert, structured logging for the other 5 cron jobs, alert delivery sink (syslog/webhook — PO decision U-21 still open).

---

## 1. Scope (G4)

- Safe container restart procedure for app container (`callcenter-web-app-1`).
- Watchdog redesign: gate restart on `core show channels == 0` (0 active calls).
- PBX reload redesign: gate `pbx_reload.sh` on 0 active calls + clear `.reload-pending`.
- Structured cron logging + alerting (all 6 cron jobs).
- MariaDB sync staleness alert (`lastok` age > 24h).

**Decision G4 says:** Do NOT restart any Production container until: SSH restored, active calls/recordings checked, restart impact understood, rollback/recovery procedure exists, explicit execution approval obtained.

---

## 2. Preconditions (all must hold before any restart)

1. PO execution approval for G4 container-restart window.
2. SSH access to 192.168.250.42 restored + verified.
3. `core show channels concise` → 0 active calls (Asterisk CLI).
4. Recordings checked (no in-progress recording).
5. Rollback build tagged + pre-tested (old image tag recorded).
6. Alert armed for restart job.

No restart without all six.

---

## 3. Execution procedure (server-side)

### Step 0 — Read-only audit (before any restart)
- `docker ps` — confirm container names/status: `callcenter-web-app-1`, `callcenter-web-pbx-1`, coturn container.
- `docker exec callcenter-web-pbx-1 asterisk -rx "core show channels concise"` → parse `Total X channels` → must be 0.
- Check recording spool: `/opt/callcenter-web/pbx-spool-gen/` for in-progress recordings.
- Check `.reload-pending` flag: `/opt/callcenter-web/pbx-spool-gen/.reload-pending`.
- Record current cron jobs: `crontab -l` (root) + any systemd timers.

### Step 1 — App container restart (only if /health failing AND 0 active calls)
```bash
# Verify 0 active calls first
calls=$(docker exec callcenter-web-pbx-1 asterisk -rx "core show channels" 2>/dev/null \
  | grep -oE "Total [0-9]+ channels" | grep -oE "[0-9]+")
if [ "$calls" != "0" ]; then
  echo "DEFERRED: $calls active calls"; exit 1
fi
docker restart callcenter-web-app-1
# Verify health after restart
curl -s -m 5 http://127.0.0.1:3006/health  # expect ok/db:ok
```

### Step 2 — PBX reload (only if `.reload-pending` exists AND 0 active calls)
```bash
if [ -f /opt/callcenter-web/pbx-spool-gen/.reload-pending ]; then
  calls=<active call count as above>
  if [ "$calls" = "0" ]; then
    /opt/callcenter-web/pbx_reload.sh
    rm -f /opt/callcenter-web/pbx-spool-gen/.reload-pending
  else
    echo "DEFERRED: $calls active calls"; exit 1
  fi
fi
```
**Note:** Asterisk 20.21 `module reload res_pjsip.so` does NOT re-parse `pjsip.conf`. Verify reload scope against live build before gating (U-20).

### Step 3 — Structured cron logging + alerting
Each of 6 jobs logs to `/var/log/cc-cron-<job>.log`:
- `timestamp, job, exit_code, duration_s, output_tail`
- Alert on non-zero exit or missed run.
- MariaDB sync alert: `pg2mariadb.lastok` age > 24h → alert.

Jobs:
| Job | Schedule |
|-----|----------|
| PG dump | `30 3 * * *` |
| Dump cleanup | `45 3 * * *` |
| Recording cleanup | `0 4 * * *` |
| App watchdog | `*/5 * * * *` |
| PBX reload | `*/1 * * * *` |
| MariaDB sync | `0 2 * * *` |

**Alert delivery sink:** none exists today — choose (syslog/mail/webhook) — PO decision (U-21).

---

## 4. Verification tests (W3 exit criteria)
| Test | Expected |
|------|----------|
| /health failure + 0 active calls | watchdog restarts app |
| /health failure + >0 active calls | watchdog defers; alert fires |
| `.reload-pending` + >0 active calls | PBX reload deferred; no media disruption |
| `.reload-pending` stuck > N minutes | stuck-flag alert fires |
| MariaDB sync failure | non-zero exit logged; alert fires |
| `lastok` > 24h stale | staleness alert fires |

---

## 5. Rollback
- App restart rollback: `docker tag callcenter-web-app:rollback-pre-g4 callcenter-web-app:local; docker compose up -d app`.
- PBX reload: no DB change; if media disrupted, restart PBX container at 0 active calls with previous config.
- Cron changes: revert crontab from backup.

---

## 6. Coordination constraints
- Not combined with W6/W7/W8.
- Restart only at 0 active calls (AGENT-PROTOCOL #3).
- No server access until SSH restored.

---

## 7. Open unknowns (server-dependent)
| # | Unknown |
|---|---------|
| U-9 | Container status after 17-day outage (Asterisk CLI available?) |
| U-19 | `pbx_reload.sh` content — whether it already gates on calls |
| U-20 | Asterisk 20.21 `core show channels` output format on live build |
| U-21 | Alert delivery mechanism choice (PO decision) |

---

**Awaiting: restored SSH access + PO execution approval (G4) before W3.** No restart without both.
