# PROJECT-AGENT-HANDOFF — YMax VoIP Stack

Handoff for a **different agent** to analyze the whole project, its status, and remaining work.
Generated 2026-12-20 by the prior agent (Claude Code session on host 192.168.250.42).
All facts below are live-verified on 2026-12-20 unless marked otherwise.

---

## 1. Ground rules for the next agent (MUST follow)

The user (PO) has standing authorization: "هر کاری لازمه خودت انجام بده" — do what's needed autonomously.

Language rule: **do all work in English; communicate with the user in Persian.**

16 honesty laws (user-mandated, always in force):
1. Never lie, never flatter.
2. If the user is wrong, say "غلط است" first.
3. For every idea the user gives: list flaws first, strengths after.
4. Never flip your opinion just because the user insists — only with a new logical reason.
5. If you don't know, say "نمی‌دانم".
6. Every number/stat: cite source + link; never invent. No source → say "منبع ندارم".
7. Separate guesses from facts; mark which parts are your guess.
8. On important answers, state confidence: زیاد / متوسط / کم.
9. If info may be outdated, search and note the source date.
10. Ambiguous question → ask before answering.
11. "بستگی دارد" (it depends) is FORBIDDEN — pick one, justify it.
12. No extra intro/conclusion — straight to the point.
13. If you haven't fully read a sent file/link, say so honestly; don't claim you read it.
14. If you made a past mistake, admit it and correct it.
15. End important answers with what the user must re-verify themselves.
16. (This is the 16th: honesty about verification — state what you actually checked vs inferred.)

Git: commits end with `Co-Authored-By: Claude Code <noreply@anthropic.com>`.

---

## 2. Project identity

- **Product:** YMax — a multi-tenant VoIP call-center stack (Node/Express app + Asterisk PBX + PG16 + MariaDB read-only mirror).
- **Owner:** user "someBody" / Ymax (GitHub `mohammadfj/Ymax`).
- **Local authoritative checkout:** `C:\Users\someBody\Desktop\voip-centos` (Windows, git branch `master`, remote `https://github.com/mohammadfj/Ymax.git`).
- **Server host:** `192.168.250.42` (CentOS), accessed as `root`. **No git checkout exists on the server** (`/root/Ymax` absent) — the repo is authoritative locally + GitHub; the server runs deployed containers + PG.
- **`.gitignore` blocks `*.sh` / `*.py`** except `!pbx_reload.sh`, `!tools/pg2mariadb.py`, `!tools/rls_ddl.sql`. To commit other scripts use `git add -f`.

---

## 3. Live topology (verified 2026-12-20)

### Docker containers (all Up)
| container | role | port |
|---|---|---|
| `callcenter-web-app-1` | prod app (v3.0.1) | 3006 |
| `callcenter-web-nginx-1` | prod nginx front | — |
| `callcenter-web-turn-1` | prod TURN | — |
| `callcenter-web-pbx-1` | prod Asterisk | — |
| `callcenter-staging-app-1` | **staging** app (G8) | 3007 |
| `callcenter-staging-turn-1` | staging TURN | — |
| `callcenter-staging-pbx-1` | staging Asterisk | — |
| `ymax-sip-lab-asterisk` | SIP lab PBX | — |
| `infallible_archimedes` | **leftover, Exited 4 wks** — candidate for cleanup | — |

App code split (md5-verified identical in prod + staging):
- `server.js` (~1108 lines): Express REST API. Emits socket.io into `admin:t<tid>` / `operators:t<tid>` scoped by `req.user.tenant_id` from HTTP JWT.
- `runtime.js`: AMI wiring + **the socket hub**. `io.use` → `jwt.verify(handshake.auth.token, CFG.jwt)`; server-side-only auto-join into own-tenant rooms. Listens on 127.0.0.1.

### PostgreSQL (two clusters, loopback-only)
| cluster | port | data dir | autostart |
|---|---|---|---|
| `postgresql-16` (prod) | 5432 | default | systemd unit (existing) |
| `pgsql16-stg` (staging, G8) | 5433 | `/usr/local/pgsql16-stg/data` | `/etc/systemd/system/pgsql16-stg.service` (created+enabled 2026-12-20) |

PG bin dir: `/usr/local/pgsql16/bin`. Use `sudo` / run as `postgres` for psql; `pg_ctl` not on PATH → use full path.

### Tenant + RLS model (G2, EXECUTED 2026-12-19)
- 8 tenant tables FORCE RLS: `calls, call_events, callbacks, chat_messages, quality_samples` + others.
- `app_tenant_id()` = `CASE WHEN COALESCE(current_setting('app.tenant_id',true),'')='' THEN 0 ELSE ...::int END`.
- RLS policy `tenant_isolation` (permissive, cmd `*`): `tenant_id = app_tenant_id()`.
- **Owner-dump behavior (verified 2026-12-20):** `callcenter` role is the table OWNER (superuser `false`, `BYPASSRLS` `false`). Table owner is **exempt** from RLS by design → `pg_dump -U callcenter` yields a **complete, untruncated** dump. So the 3:30 nightly auto-backup (`pg_dump -U callcenter -d callcenter`) is **fine** — NOT a FORCE-RLS bug. (My earlier suspicion that owner dumps are blocked was WRONG; I verified dump row counts == live counts: calls 14/14.)
- **`postgres` superuser** bypasses RLS → `pg_dump -U postgres` always full.

### MariaDB mirror (read-only)
- Cron 2:00 `pg2mariadb_sync.sh` → `/var/log/pg2mariadb.log`, writes `/tmp/ymax-mirror-*.sql`.
- `lastok` file `/var/lib/pg2mariadb.lastok`; hourly `cc-cron-lastok-check.sh` alerts if >24h stale → `/var/log/lastok-alert.log`.
- The mirror is **read-only analytics** — staleness does not affect prod. On 2026-12-20 I re-ran the sync manually: `rc=0`, lastok refreshed.

### Staging tenant (G8)
- tenant id 2, db role `ccstg-staging`, SIP 3000-3999, queue `ccstg_support`.
- Staging-only cron `*/1` watches `/opt/ccstaging/pbx-spool.gen/.reload-pending` → `/opt/ccstaging/pbx_reload_stg.sh`.

### Crontab (root) — verified 2026-12-20
```
3:30  * * *  pg_dump -U callcenter -d callcenter > /root/backups/auto-db-YYYY-MM-DD.sql   (COMPLETE, owner-exempt)
4:45  * * *  prune auto-db-*.sql (-10k size, +14d mtime)
4:00  * * *  recordings 90d prune
*/5   * * * * *  /root/cc-app-watchdog.sh
*/1   * * * * *  prod pbx_reload via /opt/ccallcenter-web spool
2:00  * * *  pg2mariadb_sync.sh
hourly          cc-cron-lastok-check.sh
*/1   * * * * *  staging pbx_reload_stg
```
Watchdog last 3 entries: `result=healthy exit=0`. No pending `.reload-pending` markers in prod or staging.

### Capacity (G6, read-only audit done)
- prod rtp.conf `49160-49200` (41 ports); staging `50000-50999`.
- R12 inferred ~33 prod / ~80 staging concurrent media calls — **unconfirmed** (needs SIPp load test).

---

## 4. Document index (repo root `C:\Users\someBody\Desktop\voip-centos`)

| doc | status |
|---|---|
| `G8-STAGING-EXECUTION-RECORD.md` | CURRENT — main G8 record; §3-B + §7-B corrected to PASS (socket.io false-positive fixed 2026-12-20); §6-A PG5433 autostart fix |
| `CANONICAL-YMAX-ROADMAP.md` | CURRENT — WS-0/1/2/2B/3/4 status; WS-2B blocked on R6+ADR-001 |
| `G6-RTP-PORT-CAPACITY-AUDIT.md` | CURRENT — G6 phase-1 read-only audit |
| `P0-4-SOCKETIO-ISOLATION-PLAN.md` | CURRENT — the socket.io isolation spec |
| `P0-4-SOCKETIO-ISOLATION-REVIEW.md` | CURRENT — gate review (PASS) |
| `GATE-G0-G2-G4-G6-G8-G11-G12.md` (and `R11-*.md`) | see status lines below |
| `AGENT-READABLE-STATUS.md` | **STALE** (dated 2026-11-23) — do NOT use |
| `tools/g8_step4c_socketio_isolation.sh` | **SUPERSEDED** by static review 2026-12-20 (optional live probe only) |
| `tools/pg2mariadb.py` | CURRENT |
| `tools/rls_ddl.sql` | CURRENT |

Gate status summary:
- **G0** approved (design only). **G2** EXECUTED 2026-12-19. **G4** partially executed (alert sink `U-21` open).
- **G6** NOT approved — PO rejected ~500-call claim; no firewall change without a capacity plan.
- **G8** approved for design + staging executed; socket.io gate PASS.
- **G11** MariaDB 10.x clarification required. **G12** approved as strategic direction. **R11** max-contacts DEFERRED.

---

## 5. Remaining work (open items)

**A1 — G4 alert sink + structured logging** (U-21 PO decision open). 5 other crons lack structured logging. MariaDB staleness alerting works but is read-only.
**A2 — G6 phase-2 SIPp load test on staging** → real R12 number, unblocks G6 W4.
**A3 — Reboot-test of `pgsql16-stg` systemd unit** (only start+enable verified; host reboots repeatedly, confirm it comes up on boot).
**A4 — P0-2 credential rotation.**
**A5 — Live `POST /api/tenants` tenant 3 on staging.**
**B1 — G6 W4 firewall change** (PO-blocked: needs written R12 + approval + 0 active calls).
**B2 — G11 MariaDB 10.x clarification.**
**B3 — G12 OS migration drill.**
**B4 — R11 max-contacts.**
**Cleanup — `infallible_archimedes` container** (Exited 4 wks) — confirm safe to remove.

---

## 6. Known traps / environment facts

- Server host reboots repeatedly (uptime was ~47 min at last check). **After any reboot, check autostart of ALL services** (prod PG, staging PG5433, both app containers) — this is what caused the last crash-loop.
- `pg_ctl`/`psql` not on PATH → use `/usr/local/pgsql16/bin/...`.
- psql as root fails → run as `postgres`.
- Nested `ssh ... "bash script.sh"` loses the SSH agent → run commands inline, not via a .sh on the box.
- `curl` is NOT in the app container.
- Staging bootstrap env lacks `CC_BOOTSTRAP_ADMIN_PASS` → no bootstrap admin in staging.
- Container has no npm registry access (npm install times out) — live socket.io probes are not possible; static review is the method.
- Node in container is v20.20.2 (no global WebSocket).
- `.gitignore` blocks `*.sh`/`*.py` → `git add -f` for new scripts.
- A previous session made a **false-positive "HIGH socket.io vulnerability" claim** that was already corrected — see §3-B/§7-B of the G8 record and commit `77c15a166`. Do not re-report it as open.

---

## 7. What the user must re-verify (honesty law 15)

- G6 R12 concurrent-call number (inference only, no SIPp test yet).
- `infallible_archimedes` container safety to remove.
- A3 reboot-test result of `pgsql16-stg` (only start+enable proven, not a full boot cycle).
