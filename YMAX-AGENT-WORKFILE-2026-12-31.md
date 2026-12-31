# YMAX — COMPLETE AGENT WORK-FILE (2026-12-31)

Single file for a new agent to take over the whole project: identity, access, state, evidence,
repo map, what I changed, what's left, workflow, hard rules. **Contains NO secrets/credentials**
(per project policy). Every fact is evidence-classified: OBSERVED (live-verified, date) / DOCUMENTED
(repo doc) / INFERRED / UNKNOWN / STALE.

**Live check 2026-12-31 00:34 (host local 04:04):** prod app 3006 healthy (v3.0.1, db ok);
host up 1 day 2h (booted ~12-30 04:17, AFTER the 01:17 user boot — **a 4th boot in 2 days, cause UNKNOWN**);
**5 partial auto-dumps** (21/23/24/30/31, all 23,553 B); last COMPLETE dump still 2026-12-19 (57,401 B)
⇒ **12 days without a usable prod backup**.

---

## 1. Project identity

- **Product:** YMax — multi-tenant VoIP call-center: Node/Express app (REST `server.js` + socket hub
  `runtime.js`) + Asterisk (SIP) + coturn (WebRTC TURN) + PostgreSQL 16 (FORCE RLS) + MariaDB
  read-only analytics mirror + nginx.
- **Host:** `192.168.250.42` (CentOS 7, kernel 3.10.0-1160), root SSH. **All compose containers
  `network_mode: host`.** No git checkout on the server.
- **Repo (authoritative):** `C:\Users\someBody\Desktop\voip-centos` (Windows), branch `master`,
  remote `https://github.com/mohammadfj/Ymax.git` (private; user owns it). Commit attribution:
  `Co-Authored-By: Claude Code <noreply@anthropic.com>`.
- **User:** "someBody" (PO). **Language rule: do work in English; communicate with user in Persian.**
- **Tenants:** 2 live (t1: 12 calls, t2: 1 call — OBSERVED 12-21). Multi-tenant **NOT activated**
  (WS-2B blocked; do not activate).

## 2. Access I have (for the next agent)

| access | how | status 2026-12-31 |
|---|---|---|
| GitHub repo | git push/pull to `mohammadfj/Ymax` (machine has creds; works) | OK |
| Prod/staging host | `ssh -o BatchMode=yes root@192.168.250.42 "…"` (key auth, BatchMode) | OK (was down 12-30 01:18–04:17 window; verified again 12-31) |
| Prod PG 5432 | loopback on host: `/usr/local/pgsql16/bin/psql -h 127.0.0.1 -p 5432 -U postgres` | active |
| Staging PG 5433 | same bin, port 5433, data dir `/usr/local/pgsql16-stg/data`, systemd `pgsql16-stg.service` | active |
| Containers | `docker ps`; compose dirs `/opt/callcenter-web/` (prod), `/opt/ccstaging/` (staging) | 7 running + `infallible_archimedes` leftover (exited 4 wks) |
| App health | `curl 127.0.0.1:3006/health` / `:3007/health` | ok |
| **What I do NOT have** | public IP / NAT for TURN R4, npm registry from containers, prod firewall backend (iptables/firewalld greps empty 12-21), reboot root cause | UNKNOWN |

### Access paths + key locations (NO values written here — policy: never expose secrets)
- SSH key for host: machine-level (root@192.168.250.42 works with BatchMode; the key file is in the
  user's `%USERPROFILE%\.ssh` — verify before relying on it in a new environment).
- Prod PG auth for `postgres` over loopback: trust or peer via host ssh-as-root (OBSERVED dumps ran
  as root→postgres tooling; `pg_hba_file` = `/var/lib/pgsql16/data/pg_hba.conf`, data dir is
  `/var/lib/pgsql16/data` — **not** `/usr/local/pgsql16/data`).
- App DB env (OBSERVED in `/opt/callcenter-web/compose.yaml` env): `CC_DB_USER=callcenter`,
  host 127.0.0.1, port 5432; `CC_AMI_USER=callcenter`; `CC_TURN_USER=callcenter`.
  Staging: `CC_PORT=3007`, `CC_DB_PORT=5433`, `CC_TURN_USER=ccstg`.
- `.env` files exist on host per compose dir — **never copy/print values into the repo.**

## 3. Roles & RLS (OBSERVED 2026-12-21; re-confirmed rc=1 on 12-22 & 12-30)

- `postgres`: superuser=f, t, **bypassrls=t** ⇒ `pg_dump -U postgres` complete (superuser bypass
  is NOT overridden by FORCE RLS).
- `callcenter`: superuser=f, **bypassrls=f**, login=t; the app role AND owner of the tenant tables.
- FORCE RLS tables (8): `calls, call_events, callbacks, chat_messages, op_events, surveys,
  visitors, user_groups`. `quality_samples`: RLS on, **NOT forced** (owner-exempt gap ⇒ migration 006
  prepared, not executed). No RLS: `tenants, users, settings, groups, features, call_rules, migrations`.
- Policy `tenant_isolation` (permissive, `*`, `tenant_id = app_tenant_id()`);
  `app_tenant_id()` empty-GUC ⇒ 0 (fail-closed). Negative tests OBSERVED: no-GUC→0 rows,
  t1→12, t2→1. No `sip_accounts` table; SIP creds = `users.sip_secret` (migration 005).
- App pool (`/app/lib/db.js`): `qTenant`/`qSys` per-connection `SET app.tenant_id` then reset in
  `finally` with swallowed `.catch` (residual risk; upgrade = `BEGIN; SET LOCAL`).

## 4. Backup state (OP-0 — the active blocker)

- 3:30 cron `pg_dump -U callcenter` ⇒ **rc=1 since G2 (12-19)**; writes 23,553 B partial
  (truncates at `COPY public.call_events`). **5 partials on disk: 12-21/23/24/30/31.**
- 4:45 prune `find /root/backups -name auto-db-*.sql -size -10k -delete` ⇒ deletes **<10,240 B only**;
  partials (23,553 B) **survive** and masquerade as current backups. (My earlier docs wrongly said
  prune deletes them — corrected 12-22, commit 278500d36.)
- Last complete: `auto-db-2026-12-19.sql` 57,401 B / 1,580 lines / 16 COPY blocks (verified
  line-count structure 12-30).
- **Repo fix is DONE + tested (commit 6e0be8e14):** `tools/backup/cc_pg_backup.sh` (atomic
  `.partial`→verify rc+size+marker→rename; sha256 sidecar; 0600; flock-or-mkdir lock; retention
  keyed on VERIFICATION not size; never deletes newest-good or unverified legacy) +
  `tools/backup/test_cc_pg_backup.sh` **PASS=26 FAIL=0** (sandbox, mocked pg_dump).
- **NOT deployed.** Production backup is still broken as of 12-31.

## 5. Full crontab inventory (verbatim, OBSERVED 12-21/22 — re-read on host before changing anything)

```
30 3   pg_dump -U callcenter (broken, see OP-0)
45 4   prune auto-db-*.sql -size -10k -mtime +14
0 4    recordings 90d prune
*/5    /root/cc-app-watchdog.sh            (3006-only, restarts app if unhealthy AND 0 active channels)
*/1    prod: .reload-pending → /root/pbx_reload.sh
0 2    /root/tools/pg2mariadb.py sync (runs as postgres; OK)
* * * * * cc-cron-lastok-check.sh         (vs /var/lib/pg2mariadb.lastok, 24h, alerts to /var/log/lastok-alert.log; fired Dec 6 + Dec 19, recovered)
*/1    staging: /root/pbx_reload_stg.sh
```

## 6. Media/ports (G6)

- prod Asterisk RTP 49160-49200 (41 ports) **== prod coturn relay 49160-49200** (INFERRED collision,
  host network mode, untested). staging: RTP 50000-50999, TURN listen 3479, relay 49300-49399.
- prod coturn 4.6.1: `no-tls no-dtls`, `use-auth-secret` + static-auth-secret (app mints
  `<ts>:t<tid>` HMAC), `lt-cred-mech`, `stale-nonce=600`, `user-quota=0 total-quota=0`.
  `strictrtp=yes`, `icesupport=yes`.
- 33/80 prod/staging capacity figures remain **INFERRED** (no live run). G6 Stage A (SIPp) / B
  (headless-Chromium WebRTC forced-relay) **not executed** — see `G6-RTP-TURN-CAPACITY-VALIDATION.md`.

## 7. P0 security register (reconciled — `YMAX-SECURITY-REGISTER.md` is canonical)

- **P0-1a** widget credential separation — DONE (HMAC minting, no-store).
- **P0-1b** credential rotation — **DEFERRED** (row 4 P0-SEQ; my old "P0-2 rotation" label was WRONG, corrected).
- **P0-2** records IDOR — DONE (qTenant + path.basename; foreign=404).
- **P0-3** login rate-limit — DONE (20/5min IP, 6/10min user, 429, trust proxy=loopback).
- **P0-4** socket.io — **STATIC PASS only** (runtime.js:323 io.use jwt.verify; server-side-only
  joins; no global io.emit; v4 has no client-side join ⇒ cross-tenant self-join impossible).
  **Runtime test NOT run** (container has no socket.io-client, no registry access).

## 8. Reliability facts

- **Reboots:** 12-19 02:58, 12-20 05:29, 12-22 08:06, 12-30 01:17, ~12-30 04:17 — **5 boots in ~11 days,
  root cause UNKNOWN** (evidence list in `YMAX-NEXT-EXECUTION-PLAN.md` W3-A). Each reboot skips the
  3:30 backup and racily restarts staging PG (stale-pid warnings, ~26-min start observed 12-20).
- Staging = independent PG 5433 (2 tenants/13 calls), **NOT a prod replica**; no staging watchdog.
- `infallible_archimedes` (compose `callcenter-web` svc `app`) exited rc=4 ~4 wks, superseded,
  no mounts/ports ⇒ candidate cleanup (destructive ⇒ PO call).
- MariaDB mirror = analytics/reporting only, **NOT DR/failover**.

## 9. Repo map (85 top-level .md docs — start with these; rest are gate plans / history)

| doc | what |
|---|---|
| `YMAX-MASTER-HANDOFF-2026-12-30.md` | prior consolidated handoff (still accurate, this file is newer) |
| `YMAX-NEXT-EXECUTION-PLAN.md` | **work queues W1–W4 + PO decision queue — the action list** |
| `YMAX-SECURITY-REGISTER.md` | P0 reconciliation (current canonical numbering) |
| `OP-0-BACKUP-REMEDIATION-IMPLEMENTATION.md` | backup script design + 5-step deploy plan + rollback |
| `OP-0-BACKUP-VALIDATION-REPORT.md` | 26-test results + staging gaps |
| `QUALITY-SAMPLES-RLS-REMEDIATION.md` | B3 gap + migration 006 + negative-test battery |
| `POSTGRESQL-RLS-FINAL-VERIFICATION.md` | RLS matrix/roles/GUC/negative tests/backup forensics |
| `G6-RTP-TURN-CAPACITY-VALIDATION.md` | port tables + Stage A/B design |
| `STAGING-READINESS-AND-RECOVERY.md` | staging isolation + contained reboot drill |
| `YMAX-OPERATIONAL-RELIABILITY-REVIEW.md` | verbatim cron, watchdog gaps, MariaDB role |
| `YMAX-CANONICAL-ROADMAP-UPDATED.md` | WS-0..8 status (OP-0 entry updated 12-30) |
| `P0-IMPLEMENTATION-SEQUENCE.md` | P0 source of truth (row 4 = rotation DEFERRED) |
| `PROJECT-HANDOFF-CRITICAL-REVIEW.md` | audit of the 11-28 handoff (its §1.1/1.2 corrections) |
| `ARCHITECTURE.md`, `AD R-001-MULTI-TENANT-DB.md`, `YMAX-PRODUCTION-CHANGE-CONTROL.md` | design + change protocol |
| `to-ZCode-handoff.md` + `ZCODE-*` | handoffs for the ZCode agent (older) |

Key code/tools:
- `tools/backup/cc_pg_backup.sh` + `test_cc_pg_backup.sh` — **new** (commit 6e0be8e14)
- `migrations/006_quality_samples_force_rls.sql` — **new**, NOT executed
- `tools/rls_ddl.sql` (G2 DDL, predates FORCE adoption), `tools/pg2mariadb.py`,
  `tools/g8_step*.sh` (staging validation), `pbx_reload.sh` (the only committed .sh by .gitignore)
- `.gitignore` blocks `*.sh`/`*.py`/`*.sql` except `!pbx_reload.sh`, `!tools/pg2mariadb.py`,
  `!tools/rls_ddl.sql` ⇒ new scripts/migrations need `git add -f`.

## 10. What I changed in the last 2 turns (commits, all pushed)

| commit | change |
|---|---|
| `278500d36` | corrected the prune-claim error across 4 docs (partials survive prune) |
| `58568077a` | `YMAX-MASTER-HANDOFF-2026-12-30.md` |
| `6e0be8e14` | **OP-0 execution**: backup script + 26 tests (PASS) + 006 migration + quality_samples doc + security register + next-execution-plan + roadmap update |

**Nothing deployed to production. No cron, DB DDL, service, firewall, TURN, credential, or
container change on the host. No secrets written to the repo.**

## 11. What still needs doing (ranked; details in YMAX-NEXT-EXECUTION-PLAN.md)

1. **W1 staging-validate the backup script** (copy to host, real pg_dump vs 5433, ENOSPC, flock)
   → then **PO-gated 5-step prod deploy** (incl. replacing broken 3:30 line AND removing the
   competing 4:45 `-size -10k` prune; first manual full dump).
2. **W2 migration 006** staging rehearsal → PO-gated prod apply (0 active calls).
3. **W3-A** reboot root-cause evidence collection (journalctl/last/dmesg/crash).
4. **W3-B** staging watchdog (repo prep of 3007 variant of `/root/cc-app-watchdog.sh`).
5. **W3-C** `pgsql16-stg.service` ordering (`After=/Wants=network-online.target`) — design only.
6. **W4** G6 Stage A/B execution env; P0-4 live socket test (needs registry access); P0-1b rotation
   decision; archimedes cleanup.
7. Multi-tenant activation (WS-2B) stays **blocked until OP-0 closed** — broken backup under
   multi-tenant data = unrecoverable loss.

## 12. Hard rules for the next agent

- **16 honesty laws** (user-mandated): no lies/flattery; "غلط است" first; flaws before strengths;
  "نمی‌دانم" when unsure; every number needs a source else "منبع ندارم"; guess vs fact;
  confidence زیاد/متوسط/کم; no "بستگی دارد"; no claiming to have read unread files; admit past
  mistakes; end important answers with what the user must re-verify.
- **Production-change protocol (only with explicit PO approval):** verified SSH → fresh read-only
  audit → verified backup+restore → written change+rollback → separate PO approval. **If SSH is
  unavailable, STOP — do not bypass.** No prod DB change, no rotation, no restarts, no firewall/NAT,
  no deploy, no feature flags, no tenant activation, no destructive cleanup, no OS migration,
  no `docker/init.sh`, never expose secrets.
- Language: work in English, talk Persian. Git: `Co-Authored-By: Claude Code <noreply@anthropic.com>`.

## 13. PO must re-verify (my confidence notes)

- 5th reboot (~12-30 04:17) + cause — I have **no** evidence beyond `uptime`/`last`; confidence کم.
- Last complete dump really 12-19 (check for any manual dumps outside `/root/backups/auto-db-*`).
- TURN/RTP port-overlap claim is INFERRED; firewall backend UNKNOWN.
- Backup script Linux behavior (flock, ENOSPC, real pg_dump) untested — sandbox-only so far.
