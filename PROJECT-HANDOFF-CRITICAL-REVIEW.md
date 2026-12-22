# PROJECT-HANDOFF-CRITICAL-REVIEW
Audit of `PROJECT-AGENT-HANDOFF.md` against live evidence. Verification date: 2026-12-21.
Labels: OBSERVED / DOCUMENTED / INFERRED / UNKNOWN / CONFLICTING.

## 1. CRITICAL ERRORS IN THE HANDOFF (corrections)

### 1.1 §3 RLS/backup claim — WRONG (CONFLICTING → corrected OBSERVED)
- Handoff claimed: "`pg_dump -U callcenter` is complete because table owner is RLS-exempt."
- **FALSE.** FORCE ROW LEVEL SECURITY **overrides** the owner exemption in PostgreSQL 16
  (PG16 release notes: RLS now applies to the table owner when FORCE RLS is set).
- OBSERVED (2026-12-21): `pg_dump -h 127.0.0.1 -p 5432 -U callcenter -d callcenter` → **rc=1**:
  ```
  pg_dump: error: query failed: ERROR:  query would be affected by row-level security policy for table "call_events"
  HINT:  To disable the policy for the table's owner, use ALTER TABLE NO FORCE ROW LEVEL SECURITY.
  ```
- Result: dump is **partial** (schema for 15 tables + ONLY `COPY public.call_events` — 23,553 bytes).
  CORRECTION (2026-12-22 re-verification): the 4:45 prune `find -size -10k -delete` deletes files
  **under 10,240 B**; the 23,553 B partial is **retained**, not deleted. Worse failure mode than first
  reported: a near-current partial masquerades as a good backup and survives pruning.
- OBSERVED 2026-12-22: host rebooted 08:06 (uptime 2 min at check); no `auto-db-2026-12-22.sql` and no
  03:30 CROND entry for Dec 22 (host down at that time) → last complete dump still 2026-12-19.
- OBSERVED: `/root/backups/auto-db-2026-12-19.sql` = 57,401 B (full, pre-G2-era, 1,580 lines with all data).
  `/root/backups/auto-db-2026-12-21.sql` = 23,553 B, 0 data rows.
- **Conclusion: the nightly prod backup has been broken/undetectable since G2 executed (2026-12-19).**
  The last full auto-backup is 2026-12-19. Cron redirects stderr to /dev/null → silent failure.
- This is an operational blocker (no usable current backup of prod). Fix options (PO decision):
  change cron to `pg_dump -U postgres` (mirrors the 2:00 mirror cron, superuser bypasses RLS),
  or `pg_dump --no-... ` no; `ALTER TABLE ... NO FORCE` per table is NOT recommended
  (weakens security posture). **No change made** per execution rules.

### 1.2 §5 "A4 — P0-2 credential rotation" — WRONG LABEL
- OBSERVED: `P0-IMPLEMENTATION-SEQUENCE.md` row 4: "P0-1 credential rotation decision — DEFERRED".
  P0-2 is **Records IDOR** (vulnerability class), verified DONE. Rotation is tracked under P0-1.
- Corrected item name: **A4 = credential-rotation decision (P0-1, DEFERRED)**, independent of P0 numbering.

### 1.3 §3 "8 tenant tables FORCE RLS" — INCOMPLETE
- OBSERVED pg_class (2026-12-21): FORCE RLS = 8 tables:
  `call_events, callbacks, calls, chat_messages, op_events, surveys, visitors, user_groups`.
  `quality_samples` has RLS on but **not** forced (owner=callcenter → exemption applies → gap for that table only).
- `sip_accounts` does NOT exist as a table (handoff/earlier docs referenced it; actual SIP creds live
  in `users` via migration 005_add_sip_secret.sql — column `sip_secret`, not a separate table). UNKNOWN if docs elsewhere assume `sip_accounts` table.

### 1.4 §3 staging RTP range — INCONSISTENT WITH G6 AUDIT DOC
- Handoff: staging rtp.conf 50000-50999.
- OBSERVED: **prod** `/etc/asterisk/rtp.conf` in `callcenter-web-pbx-1`: 49160-49200 (41 ports — matches G6 doc).
  **staging** rtp.conf: 50000-50999.
  **Staging coturn** (live container): min-port 49300 / max-port 49399, listening-port 3479.
  **Prod coturn** (live container): min-port 49160 / max-port 49200, listening-port 3478.
  → **prod TURN relay range == prod Asterisk RTP range (49160-49200)**: TURN and Asterisk share the same
  UDP host ports under `network_mode: host`. INFERRED: a media flow allocated by TURN may collide with a
  port Asterisk wants, or vice versa. Not tested. Flagged for G6 test design; no change made.

### 1.5 §5 "Cleanup — infallible_archimedes" — CONTEXT RECOVERED (OBSERVED)
- Container is the compose **app** service of project `callcenter-web` (label `com.docker.compose.service=app`),
  exited code 4, ~4 weeks old, **no mounts, no ports, no links, restart=always-policy but not running**.
  INFERRED: leftover of an old `docker-compose up` that was superseded by `callcenter-web-app-1`
  (both are "app" of project callcenter-web; the running one is the current image `callcenter-web-app:local`).
  Safe-to-remove INFERRED, not verified against PO intent — leave per execution rules.

### 1.6 pgsql16-stg boot cycle — NOW OBSERVED (upgrades handoff A3)
- Host booted 2026-12-20 05:29; `systemctl status pgsql16-stg.service`: active since 2026-12-20 05:55, enabled.
  journalctl shows start attempts at 05:55 ("another server might be running" — stale pidfile race)
  then a second successful start. So: **reboot-recovery IS exercised** (unit auto-started, data dir intact).
  Residual issue: the pidfile race caused a first-attempt stall (~26 min from boot 05:29 to active 05:55).
  INFERRED cause: unit started before PG prod (5432) released something? Actually `ExecStart` used `-w`;
  the 26-min gap = systemd retry + "another server might be running" loop. Not fully root-caused. Mark INFERRED.

## 2. HANDOFF CLAIMS RE-VERIFIED AS CORRECT (OBSERVED 2026-12-21)
- All 8+1 docker containers Up (plus `infallible_archimedes` Exited — same as handoff).
- 5432/5433 loopback-only; both clusters active.
- App env: `CC_DB_USER=callcenter CC_DB_HOST=127.0.0.1 CC_DB_PORT=5432 CC_JWT=<set>` → app runs as **non-superuser `callcenter`, not bypassrls** (pg_roles: super=f, bypass=f).
- Tenant context: `app/lib/db.js` qTenant/qSys → `SET app.tenant_id=N` per pooled connection, reset `SET app.tenant_id=''` in `finally` before release (OBSERVED code lines ~739-755, 914-933). Comment notes ponytail: session-level SET; upgrade path BEGIN+SET LOCAL.
- RLS negative tests OBSERVED live: as `callcenter` with no GUC: calls=0; tenant_id=1: 12; tenant_id=2: 1. SELECT isolation works. INSERT/UPDATE/DELETE protection: policies are `*` cmd (all commands) — OBSERVED pg_policy: `tenant_isolation` permissive `*` on all 8 force-RLS tables.
- Crontab reproduced exactly (OBSERVED `crontab -l`): 3:30 backup, 4:45 prune, 4:00 recordings, */5 watchdog, */1 prod reload, 2:00 mirror, hourly lastok, */1 staging reload. Matches handoff §3.
- Watchdog: restart only when /health bad AND 0 active channels (OBSERVED script).

## 3. GATES / ROADMAP RECONCILIATION (DOCUMENTED vs OBSERVED)
- `GATE-G2-USER-GROUPS-RLS-EXECUTION-PLAN.md` = executed 2026-12-19 → matches live RLS matrix.
- `GATE-G4-WATCHDOG-RESTART-EXECUTION-PLAN.md` = executed (watchdog live) BUT "alert sink U-21" remains open — handoff A1 correct.
- `GATE-G6-...` = NOT APPROVED; handoff A2/B1 consistent.
- `AGENT-READABLE-STATUS.md` stale (2026-11-23) — confirmed.
- `CURRENT-STATE-RECONCILIATION.md`, `HANDOFF-CLAIM-RECONCILIATION.md`, `INDEPENDENT-HANDOFF-AUDIT.md` exist — prior reconciliations; this review supersedes the backup/RLS section of all of them.

## 4. NEW BLOCKER SURFACED (not in handoff)
- **PROD BACKUP LOST SINCE 2026-12-19** (see §1.1). Highest-priority operational item now:
  restore a working nightly backup (`-U postgres`) with rc-checked logging + retention. Requires PO approval (production change). Until then, recommend manual `pg_dump -U postgres` snapshot (read-only op on source, write to /root/backups — a write to host FS; borderline — needs PO sign-off).

## 5. WHAT USER MUST RE-VERIFY
- §1.4 port overlap 49160-49200 shared by prod TURN + prod Asterisk (inferred, untested).
- §1.6 26-min pgsql16-stg start delay root cause (inferred).
- Last full auto-backup date = 2026-12-19 (verify no later full dump exists: only `/root/backups/auto-db-*.sql` series checked; manual dumps may exist elsewhere — unknown).
