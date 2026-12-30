# YMAX MASTER HANDOFF — 2026-12-30

Consolidated status for a new analysis agent. This document + the 7 linked audit docs + git history form the complete picture. Supersedes: `PROJECT-AGENT-HANDOFF.md`, `AGENT-READABLE-STATUS.md`.

## 0. Data currency — READ THIS FIRST

| fact | as of | evidence |
|---|---|---|
| Backup state, RLS behavior, P0 status | **2026-12-22** | last live SSH audit (committed 278500d36) |
| SSH reachability | **2026-12-30: FAIL** | host answers ICMP ping (0% loss) but TCP 22 times out; per audit rule, no bypass attempted |

Between 2026-12-22 and 2026-12-30: **no new evidence collected.** Everything below dated after 12-22 is INFERRED.

**Confidence:** facts at 12-22 = زیاد; state as of 12-30 = کم (8 days, no visibility).

**First action for the next agent:** `ssh -o BatchMode=yes root@192.168.250.42 uptime`. If it connects, re-run the §4 re-verify checklist BEFORE acting.

## 1. Project

YMax = multi-tenant VoIP call-center: Node/Express (`server.js` REST + `runtime.js` socket hub) + Asterisk (SIP) + coturn (WebRTC) + PG16 (FORCE RLS) + MariaDB read-only analytics mirror + nginx.

- Host: `192.168.250.42` CentOS, root SSH. All containers `network_mode: host`.
- Prod: app 3006, PG 5432, TURN 3478 (relay 49160-49200). Staging: app 3007, PG 5433, TURN 3479 (relay 49300-49399).
- Tenants live: 2 (tenant 1: 12 calls; tenant 2: 1 call) as of 12-22.
- Git: `C:\Users\someBody\Desktop\voip-centos`, branch `master`, remote `mohammadfj/Ymax`. Docs live in this repo; the server has no checkout.
- Rule: work in English, talk to user in Persian.

## 2. Ground rules (binding on the next agent)

- 16 honesty laws (see §1 of `PROJECT-AGENT-HANDOFF.md`): no lies, "غلط است" first, cite sources or "منبع ندارم", guess-vs-fact labels, confidence levels, no "بستگی دارد".
- Commits end: `Co-Authored-By: Claude Code <noreply@anthropic.com>`
- `.gitignore` blocks `*.sh`/`*.py` except `!pbx_reload.sh`, `!tools/pg2mariadb.py`, `!tools/rls_ddl.sql` → `git add -f` for others.
- **Production-change protocol (only if PO explicitly approves):** verified SSH → fresh read-only audit → verified backup+restore test → written change+rollback plan → separate explicit PO approval. If SSH is unavailable, STOP — do not bypass.

## 3. What is DONE (all verified live 2026-12-19/21)

| item | proof |
|---|---|
| G2 multi-tenant RLS | 8 tables FORCE RLS; negative tests: no-GUC→0 rows, t1→12, t2→1 (fail-closed) |
| P0-1 TURN credential rotation | per-tenant HMAC minting; Cache-Control no-store; verified |
| P0-2 records IDOR | qTenant + path.basename; foreign access → 404; verified |
| P0-3 login brute-force | loginguard 20/5min/IP, 6/10min/user, 429; trust proxy=loopback |
| P0-4 socket.io isolation | STATIC PASS (runtime.js:323 io.use → jwt.verify; server-side-only joins; no global io.emit). LIVE cross-tenant test NOT run (no socket.io-client in container, no npm registry access) |
| G8 staging env | app 3007 + independent PG 5433 (2 tenants/13 calls) + coturn 3479 + systemd autostart for pgsql16-stg |
| pg2mariadb mirror | analytics only, NOT DR; cron 2:00 sync as postgres; hourly lastok-check with 24h alert |
| App watchdog | */5 on 3006 only; restarts app if unhealthy AND 0 active channels; **no staging watchdog** (open gap) |

## 4. OPEN ITEMS — ranked

### OP-0 (BLOCKER, actively degrading since 2026-12-19) — prod backup broken
- `pg_dump -h 127.0.0.1 -p 5432 -U callcenter -d callcenter` → **rc=1** (PG16 FORCE RLS overrides owner exemption; error on `call_events`). Verified 12-21 AND 12-22.
- Nightly cron 3:30 writes partials: 12-21 file = 23,553 B (partial). **Prune 4:45 (`-size -10k`) does NOT delete it** (threshold 10,240 B < 23,553 B) → partial masquerades as current backup.
- Last COMPLETE dump = `/root/backups/auto-db-2026-12-19.sql` (57,401 B). No 12-22 dump (host was down 03:30; booted 08:06).
- **Prepared fix (NOT executed — needs PO approval):** cron → `pg_dump -U postgres` + rc check + `/var/log/pg-backup.log`; prune keep ≥100k; one manual full dump; rollback = restore old cron line.
- **PO sub-decision:** allow a manual `pg_dump -U postgres` snapshot now (borderline write) before the formal fix?

### Reboot recurrence (root cause UNKNOWN)
Host rebooted 12-20 05:29 and 12-22 08:06 — 3rd in 2 days. Each reboot kills: prod app (watchdog recovers, OK), staging PG 5433 (systemd recovers, ~26-min racy start with stale-pid warnings), and **skips the 3:30 backup** (worsens OP-0). Next agent: check `journalctl` / `last reboot` / `mcelog` / UPS logs.

### P0-1 (DEFERRED) — credential rotation
Naming trap: rotation is **P0-1**, NOT P0-2 (P0-2 = IDOR, done). Deferred per `P0-IMPLEMENTATION-SEQUENCE.md` row 4. Plan in `CREDENTIAL-DEPENDENCY-AND-ROTATION-PLAN.md`.

### G6 — media capacity: two STAGES never executed
- Stage A: SIPp load test (10 concurrent × 30 min, p95 setup <500 ms, no port exhaustion). Stage B: headless-Chromium WebRTC, forced TURN relay, bidirectional audio + coturn allocation logs.
- INFERRED risk (untested): prod TURN relay range 49160-49200 **==** prod Asterisk RTP range 49160-49200 (host network mode). Staging ranges are disjoint.
- `strictrtp=yes`, `icesupport=yes` on prod.

### quality_samples RLS gap
`quality_samples` has RLS ON but is NOT force-RLOped… (correct:) NOT FORCE ROW LEVEL SECURITY → owner-exempt; app role is owner ⇒ gap. Fix: `ALTER TABLE quality_samples FORCE ROW LEVEL SECURITY;` — pending PO approval.

### Cleanup / hardening (deferred, destructive ⇒ PO call)
- `infallible_archimedes` container: exited rc=4 ~4 weeks, superseded app container, no mounts/ports.
- Staging: no watchdog, no `After=` boot ordering on pgsql16-stg.
- App pool GUC reset (`db.js` finally `SET app.tenant_id=''` with swallowed `.catch`) — upgrade path: `BEGIN; SET LOCAL` (low priority).

## 5. Docs index (all in repo root; `*.md`)

| doc | role |
|---|---|
| **YMAX-MASTER-HANDOFF-2026-12-30.md** | this file — start here |
| PROJECT-AGENT-HANDOFF.md | prior handoff (12-20) — contains 2 errors corrected below |
| PROJECT-HANDOFF-CRITICAL-REVIEW.md | audit of that handoff; §1.1/§1.2 = the corrections |
| POSTGRESQL-RLS-FINAL-VERIFICATION.md | RLS matrix, roles, GUC, negative tests, OP-0 forensics |
| G6-RTP-TURN-CAPACITY-VALIDATION.md | port tables, Stage A/B design |
| STAGING-READINESS-AND-RECOVERY.md | staging isolation, boot-cycle evidence, contained reboot drill |
| YMAX-SECURITY-MASTER-CHECKLIST.md | P0-1..4: fix/evidence/remaining risk/acceptance |
| YMAX-OPERATIONAL-RELIABILITY-REVIEW.md | cron inventory verbatim, watchdog gaps, MariaDB role |
| YMAX-CANONICAL-ROADMAP-UPDATED.md | OP-0 workstream + decision items + dependency order |
| P0-IMPLEMENTATION-SEQUENCE.md | P0 status source of truth (row 4: rotation = P0-1 DEFERRED) |

The prior handoff's two errors (both corrected in the docs):
1. §3 owner-dump claim ("pg_dump -U callcenter complete, no bug") — **FALSE**: PG16 FORCE RLS breaks it, dump rc=1.
2. "4:45 prune silently deletes the partial" — **FALSE**: threshold is 10,240 B; the 23,553 B partial survives.
(Plus my P0-2/rotation mislabel — rotation is P0-1.)

## 6. User re-verification list

- Reboot root cause (3 in 2 days; still UNKNOWN).
- Whether a manual full `pg_dump -U postgres` should run before the OP-0 cron fix.
- Last full dump really = 12-19? (check for manual dumps outside `/root/backups/auto-db-*`).
- Firewall backend (iptables/firewalld greps came back empty 12-21) — re-check when SSH works.

## 7. Decision queue for PO

1. Approve OP-0 execution (change+rollback in roadmap §3-5)? ← recommended, only actively-degrading blocker
2. Allow manual full snapshot now?
3. Schedule P0-1 rotation.
4. Run G6 Stage A then B (staging first).
5. `quality_samples` FORCE RLS.
6. archimedes cleanup + staging watchdog + boot-ordering.

---
*Generated 2026-12-30. Evidence: live 12-22 + static 12-30. SSH was down on 12-30 — no live re-audit performed.*
