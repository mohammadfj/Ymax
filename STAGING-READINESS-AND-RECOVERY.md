# STAGING-READINESS-AND-RECOVERY
Verification date 2026-12-21. G8 staging env, host 192.168.250.42.

## 1. Isolation assessment (component by component)

| component | staging instance | isolation vs prod | status (OBSERVED) |
|---|---|---|---|
| App | `callcenter-staging-app-1` :3007, image `callcenter-web-app:local` | own port, own env (CC_DB_PORT=5433, CC_JWT from ccstaging/.env, CC_PUBLIC_ORIGIN same host) | ✓ separate process/port. Image **shared** with prod (`callcenter-web-app:local`) — code same, acceptable for parity |
| PostgreSQL | `pgsql16-stg` :5433, data dir `/usr/local/pgsql16-stg/data` | separate cluster, loopback-only, trust auth | ✓ separate data dir. **trust auth on loopback** — acceptable on LAN host, document it |
| Asterisk | `callcenter-staging-pbx-1` | `network_mode: host` ⇒ **shares host network namespace with prod PBX**; SIP 5060 is one port host-wide — staging PBX must use different SIP ports or separate instance | ⚠️ host-network means SIP/RTP ports are host-global; separation is by container/instance, not by netns. RTP 50000-50999 avoids prod 49160-49200 (OBSERVED) |
| SIP resources | tenant 2, SIP 3000-3999, queue `ccstg_support` | distinct range from prod | ✓ |
| Recording storage | OBSERVED app env `CC_REC_LOCAL`/`CC_REC_SPOOL`; staging uses own spool path under `/opt/ccstaging` or app volume | verify path distinct from prod `/var/lib/callcenter/recordings` | UNKNOWN — re-verify staging recording path |
| TURN | `callcenter-staging-turn-1` :3479, relay 49300-49399 | distinct port + range from prod (3478/49160-49200) | ✓ |
| Secrets | `/opt/ccstaging/.env` (CC_JWT, TURN_SECRET, SIP passes) | separate env file | ✓ OBSERVED in compose env refs |
| Cron | staging-only `*/1` `/opt/ccstaging/pbx-spool.gen/.reload-pending` → `pbx_reload_stg.sh` | separate spool + script + log (`/var/log/cc-pbx-reload-stg.log`) | ✓ |
| Tenant data | tenant_id=2 rows in **shared** prod PG cluster 5432? NO — staging cluster 5433 has its own tenants | OBSERVED: 5433 has 2 tenants/13 calls per G8 record; 5432 has 1 tenant/14 calls | ⚠️ see §1b |

### 1b. Cross-cluster data question (OBSERVED, needs PO confirmation of intent)
- Prod cluster (5432): 1 tenant, 14 calls.
- Staging cluster (5433): 2 tenants, 13 calls (per G8 record §6-A).
- The two clusters are **independent DBs** — staging is NOT a replica of prod. Good for isolation; but it means **staging cannot be used to validate prod data behavior** (different row sets). Any G2/RLS test on staging proves the schema, not prod data. Keep this in mind when "verifying on staging".

## 2. PG 5433 systemd unit (OBSERVED)
- `/etc/systemd/system/pgsql16-stg.service`: Type=forking, pg_ctl start/stop, `-o "-p 5433 -c listen_addresses=127.0.0.1"`, `-w`, `Restart=on-failure`, `WantedBy=multi-user.target`. **enabled.**
- Boot history (OBSERVED journalctl + `who -b`):
  - Host booted 2026-12-20 05:29.
  - First start attempt 05:55:08 → pg_ctl "another server might be running; trying to start anyway" → Stopped 05:55:09 → retried → active by 05:55:49 (uptime now 1d 1:12, still running).
- **Conclusion: reboot-recovery IS exercised** (unit auto-started on the 2026-12-20 boot, data dir intact). Handoff item A3 upgrades from "only start+enable verified" to "boot auto-start OBSERVED."

### Missing evidence for reboot recovery
- The **~26 min gap** between boot (05:29) and active (05:55) is unexplained (INFERRED: systemd ordering — unit may lack `After=`/`Requires=` on prod PG or network; the "another server might be running" suggests a **stale postmaster.pid** survived the crash/reboot).
- No `After=network-online.target` / no `Conflicts=postgresql-16.service` documented.
- **Not yet observed:** a clean `systemctl restart pgsql16-stg` followed by a full boot in a controlled test (the 2026-12-20 event was a real reboot but the start was racy/slow).

## 3. Controlled reboot & recovery test plan (PROPOSED — PO approval required; no production reboot)
> Rule: do NOT reboot the host (prod impact). Do a **contained** recovery drill instead.

1. **Staged unit drill (safe):**
   - `systemctl stop pgsql16-stg` → confirm 5433 down, app 3007 `ECONNREFUSED` (expected crash).
   - `systemctl start pgsql16-stg` → confirm up, app recovers (watchdog only covers 3006 prod, **staging 3007 has no watchdog** — OBSERVED: watchdog script targets `callcenter-web-app-1`/3006 only ⇒ staging app is not auto-restarted on DB loss; flag as gap).
   - `rm /usr/local/pgsql16-stg/data/postmaster.pid` only if truly stale; re-start; time it.
   - Record: time-to-healthy < target, data intact (2 tenants/13 calls), no crash-loop.
2. **Boot-order fix (documentation change only, no host reboot):** add `After=postgresql-16.service network-online.target` + a `ConditionFileNotEmpty=`/stale-pid guard to the unit. Verify with `systemd-analyze verify`. **No reboot** (needs PO approval to reload unit).
3. **Full reboot test (deferred):** only with PO sign-off, scheduled, 0 active prod calls, `after=...` in place, capture journalctl timeline.

## 4. Readiness gaps (final)
- GAP-1 (HIGH, but out of staging scope): prod nightly backup broken — see POSTGRESQL-RLS-FINAL-VERIFICATION §5. Affects whole estate, not staging.
- GAP-2: **staging app 3007 has no watchdog** (only prod 3006 covered). No auto-recovery for staging app/pbx on DB/PBX loss.
- GAP-3: pgsql16-stg unit lacks `After=` ordering + stale-pid handling ⇒ 26-min racy start.
- GAP-4: staging recording-storage path isolation not yet OBSERVED (UNKNOWN).
- GAP-5: staging cluster has its own data (not a prod replica) ⇒ cannot prove prod-data behavior.

## 5. What user must re-verify
- §3.2 boot-order fix before any real reboot.
- GAP-2 (no staging watchdog) — decide if a staging watchdog cron is wanted.
- Staging recording path isolation (GAP-4).
