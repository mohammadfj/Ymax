# YMax Next Execution Plan (2026-12-30)

Ordering rule: each step's preconditions are listed; nothing here touches Production without its own PO approval. "Repo-only" steps are done or blocked only on staging infra.

## W1 — OP-0 staging validation (UNBLOCKS the production backup fix)

| # | step | type |
|---|---|---|
| 1 | Copy `tools/backup/cc_pg_backup.sh` to staging host path (`/opt/ymax-tools/backup/`), `chmod 700` | staging deploy |
| 2 | Run once against **staging PG 5433** with `PGUSER=postgres` (superuser bypassrls=t OBSERVED on prod cluster; verify on staging cluster too) ⇒ expect full dump + marker + sha256 | staging execution |
| 3 | Negative: point `PGBIN` at a failing mock / unset GUC owner-role dump on staging ⇒ expect exit 1, no publish | staging test |
| 4 | ENOSPC test on staging (size-capped `tmpfs` mount or `fallocate`-limited dir) | staging test |
| 5 | `flock` concurrency (two simultaneous runs) on the Linux host | staging test |
| 6 | If all green: PO approves the **5-step production deployment** (implementation doc §5) | PO gate |

Deliverable: extend `OP-0-BACKUP-VALIDATION-REPORT.md` with staging results (new section, not a new doc).

## W2 — quality_samples RLS (migration 006 prepared in repo)

| # | step | type |
|---|---|---|
| 1 | Staging: apply `migrations/006_quality_samples_force_rls.sql` to staging 5433 | staging execution |
| 2 | Run the §3 negative-test battery in `QUALITY-SAMPLES-RLS-REMEDIATION.md` | staging test |
| 3 | PO gate: prod apply during 0-active-calls window | PO gate |

## W3 — operational reliability backlog

**A. Reboot investigation (evidence list, no root cause yet — none fabricated):**
collect on next host boot: `last -x reboot`, `journalctl -b -1 -p err --no-pager`, `journalctl -k --since '-48h' | grep -iE 'panic|oom|reboot|watchdog'`, `dmesg | tail -50`, UPS/`pm-log`/`acpi` event logs, `/var/crash` listing. **Root-cause candidates to test, not conclude:** kernel panic, OOM-kill of init, UPS event, manual. (Confidence: کم on cause; زیاد on "no cause established in any doc".)

**B. Staging watchdog (repo-level prep):**
- Inspect `/root/cc-app-watchdog.sh` logic (3006-only, 0-active-channels gate).
- Prepare `tools/backup/../cc-stg-watchdog.sh` variant: port 3007, same gate, log `/var/log/cc-cron-stg-watchdog.log`. **Not installed anywhere.**
- Reuse the production script's structure; do not duplicate its logic.

**C. Staging startup ordering (systemd design, not applied):**
- `pgsql16-stg.service` currently `WantedBy=multi-user.target` only. Add `After=network-online.target` and `Wants=network-online.target`; keep `Type=forking` pg_ctl. Design doc only; live service change = PO gate.

**D. G6 capacity test package (staging):**
- Stage A: SIPp script + 10-concurrent×30min scenario + acceptance (p95 setup <500ms, no port exhaustion) — fixtures prepared in `tools/g6/` (to add).
- Stage B: headless-Chromium WebRTC client with forced-TURN-relay (coturn `relay-per-destination` / `no-tcp` client config), bidirectional audio verification + coturn allocation-count log capture.
- Missing today: no SIPp config in repo, no WebRTC test harness ⇒ create minimal runnable fixtures; **execution on staging = PO gate** (load test).

## W4 — decision queue for PO (unblocking)

1. OP-0 prod deployment (W1.6) — **recommended immediate after W1 green**
2. P0-1b credential rotation (DEFERRED since 2026-11-28)
3. P0-4 live cross-tenant socket test (needs an env with npm registry access)
4. migration 006 prod apply (W2.3)
5. `infallible_archimedes` container cleanup (destructive ⇒ PO call)
6. G6 Stage A/B execution

## Do NOT do (restated from the audit rules)

No prod SSH bypass, no prod cron/DB/service/firewall/TURN change, no deployment, no credential rotation, no container/volume/backup deletion, no `docker/init.sh`, no `.env` exposure. Every line above marked "PO gate" requires the explicit approval step.
