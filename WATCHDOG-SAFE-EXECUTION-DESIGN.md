# WATCHDOG-SAFE-EXECUTION-DESIGN.md
# Watchdog & Cron Safety Execution Design (YMax Phase 3)

**Status:** PROPOSED — design only  
**Date:** 2026-12-18  
**Mode:** PLAN/DESIGN/READ-ONLY. No cron/script changes without PO approval (G4) + server access.  
**Server:** 192.168.250.42 UNREACHABLE since ~2026-12-01.

---

## 1. Current problems (OBSERVED live, Nov 29)

| Job | Schedule | Problem | Finding |
|---|---|---|---|
| App health watchdog | `*/5 * * * *` | `docker restart app` on `/health` failure, **no active-call check** | WD-01 (Important) |
| PBX reload watcher | `*/1 * * * *` | `pbx_reload.sh` when `.reload-pending` exists, **ungated**, infinite re-invoke if flag stuck | WD-02 (Medium) |
| MariaDB sync | `0 2 * * *` | Nov 29 02:00 did not run; `lastok` ~26h stale; **no alerting** | WD-03 (Important) |
| All cron | — | No structured logging; no alerting; no alert delivery sink | WD-04 (Nit) |

**Protocol constraint (AGENT-PROTOCOL #3):** Restart only at 0 active calls.

---

## 2. Design: gated watchdog & PBX reload

### 2.1 Active-call check

Use Asterisk CLI: `docker exec callcenter-web-pbx-1 asterisk -rx "core show channels concise"` → grep `channel` → count. Avoid `concise` header false-positive: parse exact summary line `Total X channels in use` (or `count` output if `concise` quirk confirmed on Asterisk 20.21).

**Gate predicate:** `active_calls == 0` → proceed; `> 0` → defer, log, alert "restart deferred N cycles".

### 2.2 Watchdog redesign (W3)

```bash
# Pseudocode — not committed; server-side script
health=$(curl -s -m 5 http://127.0.0.1:3006/health || echo FAIL)
if [ "$health" != "ok" ]; then
  calls=$(docker exec callcenter-web-pbx-1 asterisk -rx "core show channels" 2>/dev/null | grep -oE "Total [0-9]+ channels" | grep -oE "[0-9]+")
  if [ "$calls" = "0" ]; then
    docker restart callcenter-web-app-1
    log "watchdog restart (0 active calls)"
  else
    log "watchdog deferred: $calls active calls"
    alert "restart deferred N cycles"
  fi
fi
```

- Log to structured file (`/var/log/cc-watchdog.log`), not cron mail only.
- "restart deferred N cycles" alert when /health fails with active calls (counter; resets on success).

### 2.3 PBX reload redesign (W3)

```bash
# Pseudocode — not committed
if [ -f /opt/callcenter-web/pbx-spool-gen/.reload-pending ]; then
  calls=$(active call count)
  if [ "$calls" = "0" ]; then
    /opt/callcenter-web/pbx_reload.sh
    rm -f /opt/callcenter-web/pbx-spool-gen/.reload-pending
    log "pbx reload success"
  else
    log "pbx reload deferred: $calls active calls"
  fi
else
  # no-op
fi
```

- `.reload-pending` cleared on success.
- Alert-on-stuck-flag: if flag exists > N minutes → alert (prevents infinite */1 re-invoke).
- Verify `pbx_reload.sh` content on server (not read in audit — UNKNOWN whether it already gates).

### 2.4 Asterisk 20.21 note

`module reload res_pjsip.so` does NOT re-parse `pjsip.conf` (documented). Reload scope must be verified against live build before gating.

---

## 3. Structured cron logging + alerting (W3)

All 6 jobs:
- PG dump `30 3 * * *`
- Dump cleanup `45 3 * * *`
- Recording cleanup `0 4 * * *`
- App watchdog `*/5 * * * *`
- PBX reload `*/1 * * * *`
- MariaDB sync `0 2 * * *`

Each job: structured log line (timestamp, job, exit code, duration, output tail) to `/var/log/cc-cron-<job>.log`. Alert on non-zero exit or miss.

**MariaDB sync alerting (WD-03):** alert when `pg2mariadb.lastok` age > 24h; alert when sync exits non-zero.

**Alert delivery sink:** none exists today. Choose one (syslog, mail, webhook) — PO decision. No alerting infrastructure in place.

---

## 4. Verification tests (W3 exit criteria)

| Test | Expected |
|---|---|
| Simulate /health failure with 0 active calls | watchdog restarts app |
| Simulate /health failure with >0 active calls | watchdog defers; alert fires |
| `.reload-pending` with >0 active calls | PBX reload deferred; no media disruption |
| `.reload-pending` stuck > N minutes | stuck-flag alert fires |
| MariaDB sync failure | non-zero exit logged; alert fires |
| `lastok` > 24h stale | staleness alert fires |

---

## 5. Open unknowns (server-dependent)

| # | Unknown |
|---|---|
| U-9 | Container status after 17-day outage (Asterisk CLI available?) |
| U-19 | `pbx_reload.sh` content — whether it already gates on calls |
| U-20 | Asterisk 20.21 `core show channels` output format on live build |
| U-21 | Alert delivery mechanism choice (PO decision) |

---

**Awaiting PO approval (G4 container-restart window) and restored server access before W3.**
