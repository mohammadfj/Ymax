# YMAX-RECOMMENDED-IMPLEMENTATION-ROADMAP

**Prepared:** 2026-11-29 | **Basis:** Independent audit deliverables | **Final decision:** CONDITIONALLY READY (see §Final Decision)

---

## Decision framework

Each deployment window addresses ONE risk domain. Do not combine high-risk changes (RLS write-protection, watchdog gating, MariaDB cron fix, OS migration) into one window.

---

## Phase 0 — Immediate security containment (do now, PO approval for DB password rotation)

| Item | Action | Owner | Window | Blocker |
|---|---|---|---|---|
| P0-1 widget creds | Remove `auth.*` + `ice_servers[].credential` from public `/api/widget/config` response; serve creds via short-lived authenticated session endpoint | Agent | Maintenance window (Socket.IO disconnects) | PO approval |
| Rotate exposed creds | `tenants.sip_secret`, `TURN_SECRET`/`TURN_PASS` in `.env` (values were live in widget response) | PO+Agent | Immediately | PO approval |
| Remove secret from docs | Redact `PGPASSWORD=...` from `HANDOFF-REPORT-2026-11-29.md` line 221 | Agent | Immediate | None |
| P0-3 rate limit | Verify `trust proxy` matches Nginx IP; confirm `req.ip` source in `lib/loginguard.js` | Agent | Read-only first, then change | PO approval |

---

## Phase 1 — Database reliability (one window)

| Item | Action | Owner | Window |
|---|---|---|---|
| Fix MariaDB cron | Investigate why Nov 29 02:00 sync failed; restore sync; add `lastok` staleness alert (>24h) | Agent | Maintenance window |
| RLS `user_groups` defect | Either add `tenant_id` to `user_groups` or drop RLS on it (RLS-01) | Agent | Maintenance window (backup first) |
| RLS `WITH CHECK` | Add `WITH CHECK` expressions so INSERTs into other tenants are blocked | Agent | Maintenance window |
| Add alerting | `lastok` age, health watchdog failure, cron failure capture | Agent | Immediate |

---

## Phase 2 — VoIP media & TURN readiness (requires PO input)

| Item | Action | Owner | Needs PO input |
|---|---|---|---|
| R4 Public TURN | Set `CC_TURN_PUBLIC_IP` in `.env`; add `external-ip=public/lan` to coturn; reload coturn; open firewall for WAN 3478 + relay range | Agent+PO | Public IP + NAT mapping |
| Firewall RTP gap | Add rich rule accepting `50000-51000/udp` from LAN (and WAN if needed) | Agent+PO | Public/reachability intent |
| R12 capacity | Confirm concurrent-call ceiling; size RTP 50000-51000 vs expected load | PO | Expected concurrent calls |
| TURN credential rotation | Rotate `TURN_SECRET`/`TURN_PASS` after P0-1 fix completes | Agent+PO | PO approval |

---

## Phase 3 — Watchdog / automation safety (one window)

| Item | Action | Owner |
|---|---|---|
| App watchdog gating | Add `core show channels == 0` check before `docker restart app` | Agent |
| PBX reload gating | Gate `pbx_reload.sh` on 0 active calls | Agent |
| Structured cron logging | Capture cron stdout/stderr to log files + failure alerting | Agent |

---

## Phase 4 — Multi-tenant (Phase 2B prerequisites first)

| Item | Action | Owner |
|---|---|---|
| Remove `|| 1` fallbacks | Fail-closed tenant resolution in `runtime.js`, `server.js`, widget (~15 sites) | Agent |
| Fail-closed verification | 2-tenant staging: cross-tenant query → 0 rows / 404; Socket.IO cross-room → dropped | Agent+QA |
| Provisioning API | `POST /api/tenants` + auto-provision SIP + DB | Agent |
| Multi-tenant activation | Activate `tenantResolver`; PO sign-off | PO |

---

## Phase 5 — Infrastructure migration (R10, long-term)

| Item | Action | Owner |
|---|---|---|
| OS migration assessment | CentOS 7.9 → Rocky/Alma 9 or RHEL; timeline | PO |
| MariaDB upgrade | 5.5 → 10.x (tested on scratch copy first) | Agent |
| Sanctions-proof images | Air-gap or private registry for Docker pulls | Agent+Infra |

---

## Backlog (future product work)

- DM cross-tenant join check
- TURN credential auto-rotation schedule
- Health/monitoring dashboard (Prometheus or equivalent)

---

## What requires PO approval (cannot proceed without)

1. **Public IP + NAT mapping** for R4 (and `CC_TURN_PUBLIC_IP` value).
2. **DB password rotation** (`callcenter` PG password compromised via doc leak; `TURN_SECRET`/`TURN_PASS` rotation).
3. **R11** `max_contacts` policy (1 vs multi-device).
4. **R12** concurrent-call ceiling / confirm RTP range sizing.
5. **R10** CentOS 7.9 migration approach/timeline.
6. Maintenance windows for: RLS changes (backup + 0 active calls), watchdog/PBX gating, MariaDB cron fix, P0-1 widget change (Socket.IO disconnect).

---

## What can be fixed independently (agent, read-only verification first)

- Redact secret from handoff report.
- Investigate MariaDB cron failure (read logs, no write).
- Add `lastok` staleness alerting.
- Fix firewall RTP gap `50000-51000/udp` (LAN).
- Remove `|| 1` fallbacks (code change, needs testing window).
- Add RLS `WITH CHECK` + fix `user_groups` (backup-first).
- Gate watchdog + PBX reload on 0 active calls.

---

## What requires server access (all deployment actions)

SSH `root@192.168.250.42` (Tailscale `100.112.160.17`, key `id_ed25519_ymax`). All changes require backup first, 0 active calls for restarts/reloads, PO approval.

---

## What requires external network / public IP information

R4: public IP address, NAT mapping (hairpin or 1:1), `CC_TURN_PUBLIC_IP` value, external-ip line format `public/lan`.

---

## What requires a separate maintenance window

- `/api/widget/config` credential removal (Socket.IO disconnects).
- RLS DDL changes (backup + 0 active calls).
- Watchdog/PBX gating (container restarts).
- MariaDB cron fix (02:00 sync window).
- Firewall changes (brief connectivity impact).

---

## Final decision

**CONDITIONALLY READY for next implementation phase.**

**Reasons:**
- Live state is largely as documented: MariaDB native mirror live, RLS on 8 tables + `callcenter` NOBYPASSRLS verified, coturn single PID, app health OK.
- **Blocker 1 (security, immediate):** P0-1 widget credential leak is live — `/api/widget/config` returns visitor SIP password + TURN credentials without auth. Must be fixed before any public exposure or multi-tenant activation.
- **Blocker 2 (reliability):** MariaDB nightly sync missed Nov 29 (`lastok` ~26h stale, no alerting). Mirror is not current.
- **Blocker 3 (multi-tenancy prerequisite):** `|| 1` fail-open fallbacks latent across ~15 call sites; `user_groups` RLS policy vacuous; no `WITH CHECK` on policies. Cannot activate 2nd tenant.
- **Blocker 4 (documentation security incident):** PG `callcenter` password embedded in plain text in handoff report — requires rotation + redaction.

**Not blocked by:**
- R4 (deferred by user choice — no public IP wanted during development).
- R10/R11/R12 (PO decisions, not implementation blockers).

**Proceed order:** Phase 0 (security containment) → Phase 1 (database reliability) → Phase 2/3 (TURN/media + watchdog gating, needs PO input) → Phase 4 (multi-tenant, last).

**Do not:** combine OS migration with MariaDB upgrade with multi-tenant in one window; do not promote MariaDB to primary; do not activate 2nd tenant until Phase 4 pre-requisites complete.

---

## REVISED WORKFLOW — Ordered rollout (2026-12-18 workflow review output)

**Mode:** plan/design only. Server 192.168.250.42 unreachable (17-day gap); no live execution.

**Execution order:** Day-1 prep lanes L1–L6 (parallel, read-only/scratch) → strictly sequential prod windows:
W1 phase-0 security → W2 phase-1 DB/RLS → W3 phase-3 watchdog/cron → W4 phase-2b TURN+firewall → W5 phase-4a fail-closed + staging → W6 phase-4b PO activation → W7 MariaDB 10.x cutover → W8 OS migration.

**Universal per-window gate:** pg_dump completed + checksum verified; `core show channels == 0`; rollback build tagged + pre-tested; alert armed. No window opens without it.

### W1 — phase-0 security containment
Gate: PO approves maintenance window; pg_dump+checksum; core show channels == 0; rollback tagged; alert armed.
1. Remove `auth.*` + `ice_servers[].credential` from public `/api/widget/config`; serve creds via short-lived authenticated session endpoint.
2. Single rotation: `tenants.sip_secret` + `TURN_SECRET`/`TURN_PASS` + PG `callcenter` password (authoritative; W4 verifies old secret rejected — resolves double-booked rotation).
3. Redact `PGPASSWORD` literal from ALL three docs (HANDOFF-REPORT L221, YMAX-CANONICAL L100, INDEPENDENT-HANDOFF-AUDIT L24); add to `.gitignore`/exclude from staging.
4. Apply trust-proxy fix from read-only audit.
G1 exit: widget returns no SIP/TURN creds unauthenticated; old creds + PG password confirmed rejected; no PGPASSWORD literal anywhere; loginGuard rate limit live-verified.

### W2 — phase-1 DB reliability + RLS
Gate: fresh backup; 0 active calls; user_groups ADR written (add tenant_id vs drop RLS); GAP-1 pg2mariadb fix committed + verified against server log.
1. MariaDB sync restoration — root cause from L2 (pg2mariadb skip-list fix; crond/journal/mail-spool diagnosis); verify 02:00 cron actually executes.
2. Deploy lastok staleness alert (owner: W2; laststart signal + delivery sink).
3. user_groups RLS decision per ADR + WITH CHECK expressions on all RLS tables.
4. RLS DDL tenant-extension (add `users` table per GAP-4) lands here, not W5.
G3 exit: 02:00 sync runs, lastok <24h; cross-tenant INSERT into every RLS table rejected; simulated lastok>24h and cron failure each fire alert.

### W3 — phase-3 watchdog/cron gating
Gate: 0 active calls; container-restart approval; G0 done.
1. Watchdog gate: `core show channels count` / exact "Total X channels in use" parsing (avoid header false-positive); verify on live Asterisk 20.21 build.
2. `pbx_reload.sh` gated on 0 active calls (switch `concise`→`count` if L6 quirk confirmed).
3. `.reload-pending` flag clearing on success + alert-on-stuck-flag (no infinite */1 re-invoke today).
4. "restart deferred N cycles" alert when /health fails with active calls.
5. Structured cron logging for ALL jobs (PG dump 03:30, dump cleanup 03:45, recording cleanup 04:00, MariaDB sync 02:00, two gated jobs); cron-failure alert owned here (resolves 3-way duplication with W2 lastok / W5 /health).

### W4 — phase-2b TURN + firewall (PO-gated)
Gate: PO supplies R4 public IP + NAT + CC_TURN_PUBLIC_IP; R12 concurrent-call ceiling in writing (~500 from 1001-port range, NOT stale 20-call figure); 0 active calls; coturn-reload approval.
1. Apply CC_TURN_PUBLIC_IP + coturn external-ip reload (template side only — hand-edited conf is stripped on rebuild).
2. Firewall rich rules: 50000-51000/udp LAN source (public zone); WAN 3478 + relay if public intent confirmed.
3. Verify old TURN secret rejected; new works (verification only, no re-rotation).
4. R12 capacity sizing confirmation.

### W5 — phase-4a fail-closed multi-tenant (inert under flag)
Gate: GAP-1 verified on server; staging defined (PO decides staging-setup task OR test-tenant rows in prod DB per PHASE2B); residue cleanup of Phase-2B test data (ext 1000-1005 overlap, users 12/13, spool blocks).
1. Remove ~15 `|| 1` fail-open fallbacks behind feature flag (runtime.js, server.js, widget).
2. `POST /api/tenants` + auto-provision SIP + DB.
3. Extend pg2mariadb converter + RLS DDL for tenant schemas (mirror parity: row count + checksum after tenant-2 creation; spool-vs-DB check alongside).
4. 2-tenant staging: cross-tenant query → 0 rows/404; Socket.IO cross-room dropped; provisioning parity check.
No activation. G9 staging evidence produced for G10.

### W6 — phase-4b activation (PO-gated, irreversible)
Gate: G10 PO sign-off based on G9 evidence; G6 audit of all active session/JWT sources for tenant_id claim (claim-less → 403/404 immediately).
Flip `tenantResolver` flag; verify tenant_id enforced in prod. Own window, own gate.

### W7 — MariaDB 10.x cutover (dedicated window, NOT co-scheduled with W6 or W8)
Gate: G11 scratch-copy validation passed (row counts + checksums vs 5.5); image sourcing decision (Docker Hub/GCR 403 sanctions → air-gapped tarball vs private registry vs native); pg2mariadb 10.x dialect pass done.
Prod cutover with own downtime/dump-window estimate.

### W8 — OS migration
CentOS 7.9 → Rocky/Alma 9 (R10); PO timeline decision; own window.

### Open PO decisions
G0 W1 window + credential rotation + P0-3 trust-proxy · G2 user_groups ADR · G6 R4 public IP + NAT + CC_TURN_PUBLIC_IP · G6 R12 ceiling in writing · G4 container-restart window · G8 staging definition · G10 activation sign-off · G12 Rocky/Alma timeline · MariaDB 10.x image sourcing · drop "2 windows/day" figure (ungrounded; one risk-domain per window).

### Must re-verify (server unreachable)
L1/L2/L6 need SSH-read access (lib/loginguard.js + server.js:106 only on server; runtime.js/widget.js NOT in git — P0-4 line numbers from Nov-27 sample may be stale). GAP-1 fix confirmed against /var/log/pg2mariadb.log, not local diff only. RTCP pairing inference medium-confidence — confirm against live rtp.conf + Asterisk 20.21 docs at apply time.
