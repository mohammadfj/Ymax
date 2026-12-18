# ZCODE HANDOFF MASTER — Ymax VoIP Centos Project
**Date:** 2026-12-18 | **Prepared for:** another agent review | **Server:** 192.168.250.42 / mahan.opss.ir / Tailscale 100.112.160.17 | **Repo:** C:\Users\someBody\Desktop\voip-centos | **Branch:** master

---

## 1. EXECUTIVE SUMMARY

Project: Ymax multi-tenant VoIP SaaS (Node/Express v3.0.1 + Asterisk 20.21 PBX + coturn 4.6.1 + PG 16 primary + MariaDB 5.5.68 native mirror), CentOS 7.9 (EOL).

**Live state (last observed 2026-11-27/28; server 192.168.250.42 has been UNREACHABLE since ~2026-12-01 — 17-day gap):** App/PBX/Nginx/coturn containers healthy; `/health` → ok; active calls = 0; PG 16 only (MariaDB container deleted; native MariaDB running); RLS ON on 8 tables; widget endpoint P0-1 status CONFLICTING (old report says fixed, live audit says HTTP 200 returning credentials — NOT re-verified live since server downtime).

**Current phase status:** Phase 0 (security) done except P0-1 credential isolation not independently confirmed live. Phase 1 (DB/RLS) done except `user_groups` tenant_id ADR open and pg2mariadb RLS-skip regex fix uncommitted/verified. Phase 2 (media/TURN) partially: LAN firewall 443/3478/10000-10199/49160-49200/15060/22000-22100 done; RTP 50000-51000/udp LAN rule MISSING; CC_TURN_PUBLIC_IP not set (R4 deferred). Phase 3 (watchdog/cron) pending. Phase 4 (multi-tenant) pending — `|| 1` fail-open ~15 sites, tenantResolver inactive, no staging. Phase 5 (infra) pending — CentOS 7.9→Rocky/Alma, MariaDB 5.5→10.x, air-gapped images (Docker Hub/GCR 403 due sanctions).

**Server access:** root@192.168.250.42 via Tailscale 100.112.160.17 (key id_ed25519_ymax). LAN port 22 blocked. **Server unreachable at last check — all live verification blocked.**

---

## 2. COMPLETED WORK (verified where noted)

| # | Item | Evidence | Live-verified? |
|---|------|----------|----------------|
| C1 | compose.yaml fixed (YAML line 152, networks {}, db/MariaDB service removed) | AGENT-READABLE-STATUS §2 | Yes (Nov-22) |
| C2 | systemd unit PG 16 → healthy; migrations 001/002/003 registered | AGENT-READABLE-STATUS §1 | Yes |
| C3 | App restart → health `{status:ok,db:ok}` | AGENT-READABLE-STATUS | Yes |
| C4 | V1-JWT fail-fast `server.js:38` | AGENT-READABLE-STATUS §2 | Yes |
| C5 | Rebrand firuzo→ymax (24 files) | AGENT-READABLE-STATUS §2 | Yes |
| C6 | RTP port range 10000-10199 → 49160-49200 + PBX rebuild | AGENT-READABLE-STATUS §3 | Yes (live rtp.conf 49160-49200) |
| C7 | lib/db.js translateSQL v2 (balanced-paren scanners for SUM(bool), TIMESTAMPDIFF, DATE_SUB, DATE_FORMAT, ROUND(AVG); insertId/affectedRows shims) | AGENT-READABLE-STATUS §3 | Yes |
| C8 | server.js /api/callbacks, /api/chat `RETURNING id` for PG; /api/customers AND/OR precedence fix; /api/visitor/announce upsert | AGENT-READABLE-STATUS §3 | Yes |
| C9 | runtime.js survey upsert UPDATE→INSERT (no ON DUPLICATE) | AGENT-READABLE-STATUS §3 | Yes |
| C10 | public/operator dialInternal `SIP.Inviter(ua,uri,opts)` fix | AGENT-READABLE-STATUS §3 | Yes |
| C11 | max_contacts operator 2→1 (fixes 603-Decline/Forked) | AGENT-READABLE-STATUS §3 | Yes |
| C12 | P0-2 Records IDOR verified no change needed; P0-3 rate-limit IP spoofing fixed (trust proxy=loopback); P0-4 Socket.IO tenant rooms verified (deferred multi-tenant) | HANDOFF-REPORT STREAM C | Partially (P0-3 trust proxy not re-verified live) |
| C13 | RLS ENABLED on 8 tables (calls, visitors, chat_messages, surveys, call_events, op_events, callbacks, user_groups); `callcenter` role NOBYPASSRLS; `postgres` bypass | INDEPENDENT-HANDOFF-AUDIT WS-02 | Yes (psql read-only) |
| C14 | FORCE RLS APPLIED then REVERTED to NO FORCE (would break app: q()/qTenant never SET `app.tenant_id`; owner bypass blocks app reads) | Session memory | Yes (tested, then reverted) |
| C15 | pg2mariadb.py RLS-skip regex patched (single-line alternation added); manual sync succeeded (exit 0, lastok updated) | Session memory | Yes (server-side, before outage) |
| C16 | `/root/cc-cron-lastok-check.sh` created + crontab `0 * * * *` hourly staleness alert | Session memory | No (created pre-outage) |
| C17 | TURN_SECRET + VISITOR_SIP_PASS rotated; `.env.before-p0-1-rotation` backup; CC_TURN_SECRET appended | Session memory | Yes (file-level) |
| C18 | firewalld rich rules: 443, 3478 tcp+udp, 10000-10199, 49160-49200, 15060, 22000-22100 — all LAN-source 192.168.250.0/24 | Session memory | Yes |
| C19 | HANDOFF-REPORT-2026-11-29.md line 221 PGPASSWORD redacted (`[REDACTED — exposed credential, rotated]`) | Session memory | Yes (file-level) |

**Missing/failing completed items:** P0-1 widget credential isolation NOT live-confirmed (INDEPENDENT-HANDOFF-AUDIT WS-04 says HTTP 200 returns credentials); pg2mariadb RLS-skip fix uncommitted in working tree; lastok staleness ~26h at last audit; RTP 50000-51000/udp firewall rule missing; TURN_SECRET unchanged since 2026-11-27 per YMAX-CANONICAL (rotation status conflicted).

---

## 3. REMAINING WORK / OPEN ITEMS

### Phase 3 — Watchdog / automation safety (one window)
- Gate app watchdog restart + `pbx_reload.sh` on `core show channels == 0` (0 active calls)
- Structured cron logging for ALL jobs (PG dump 03:30, dump cleanup 03:45, recording cleanup 04:00, MariaDB sync 02:00, two gated jobs) + failure alerting
- `.reload-pending` flag clear-on-success + alert-on-stuck-flag (currently infinite */1 re-invoke)
- "restart deferred N cycles" alert when /health fails with active calls
- Alert delivery sink (none exists today — cron mailer/syslog/webhook)

### Phase 4 — Multi-tenant (blockers first)
- Remove ~15 `|| 1` fail-open fallbacks in runtime.js/server.js/widget → fail-closed tenant resolution
- Implement `POST /api/tenants` + auto-provision SIP + DB
- Activate `tenantResolver` (currently inactive, single-tenant id=1 everywhere)
- 2-tenant staging: cross-tenant query → 0 rows/404; Socket.IO cross-room dropped
- Residue cleanup of Phase-2B test data (ext 1000-1005 overlap tenant 1; test users id 12,13; spool blocks; queue support-3)
- Extend pg2mariadb converter + RLS DDL for tenant schemas (mirror parity check after tenant-2 creation)
- Staging environment does not exist — PO decision: staging-setup task OR test-tenant rows in prod DB

### Phase 5 — Infrastructure migration (long-term)
- CentOS 7.9 → Rocky/Alma 9 or RHEL (timeline PO decision)
- MariaDB 5.5 → 10.x scratch-copy test first, then prod cutover (dedicated window, NOT with W6/W8)
- Sanctions-proof Docker images: Docker Hub/mirror.gcr.io 403 → air-gapped tarball vs private registry vs native install

---

## 4. PO DECISIONS PENDING (G0–G12)

| Gate | Decision needed |
|------|-----------------|
| G0 | PO approves W1 maintenance window (Socket.IO disconnects); credential rotation (tenants.sip_secret, TURN_SECRET/TURN_PASS, PG callcenter password); P0-3 trust-proxy change after read-only audit |
| G2 | user_groups ADR: add tenant_id vs drop RLS (before RLS DDL window) |
| G6 | R4: public IP + NAT mapping + `CC_TURN_PUBLIC_IP` value; R12: concurrent-call ceiling in writing (~500 from 1001-port range, NOT stale 20-call figure) |
| G4 | PO approves container-restart window for watchdog gating |
| G8 | Staging definition: staging-setup task with owner OR test-tenant rows in prod DB |
| G10 | PO sign-off on multi-tenant activation (4b flag flip) based on G9 staging evidence |
| G12 | R10: CentOS 7.9 → Rocky/Alma 9 approach + timeline |
| G11 | MariaDB 10.x image sourcing (air-gapped tarball vs private registry vs native — Docker Hub/GCR 403) |
| — | Drop "at most 2 windows per maintenance day" figure (ungrounded; roadmap mandates one risk-domain per window) |

---

## 5. REVISED ORDERED WORKFLOW (2026-12-18 review output)

**Mode:** plan/design only. Server unreachable — no live execution.

**Execution order:** Day-1 prep lanes L1–L6 (parallel, read-only/scratch) → strictly sequential prod windows:
W1 phase-0 security → W2 phase-1 DB/RLS → W3 phase-3 watchdog/cron → W4 phase-2b TURN+firewall → W5 phase-4a fail-closed + staging → W6 phase-4b PO activation → W7 MariaDB 10.x cutover → W8 OS migration.

**Universal per-window gate (every window):** pg_dump completed + checksum verified; `core show channels == 0`; rollback build tagged + pre-tested; alert armed. No window opens without it.

### W1 — phase-0 security containment
Gate: PO approves W1 window; pg_dump+checksum; channels==0; rollback tagged; alert armed.
1. Remove `auth.*` + `ice_servers[].credential` from public `/api/widget/config`; serve creds via short-lived authenticated session endpoint
2. Single rotation: `tenants.sip_secret` + `TURN_SECRET`/`TURN_PASS` + PG `callcenter` password (authoritative; W4 verify-only)
3. Redact `PGPASSWORD` literal from ALL 3 docs (HANDOFF-REPORT L221, YMAX-CANONICAL L100, INDEPENDENT-HANDOFF-AUDIT L24); add to `.gitignore`/exclude from staging
4. Apply trust-proxy fix from read-only audit
G1 exit: widget returns no SIP/TURN creds unauthenticated; old creds + PG password confirmed rejected; no PGPASSWORD literal anywhere; loginGuard rate limit live-verified

### W2 — phase-1 DB reliability + RLS
Gate: fresh backup; 0 active calls; user_groups ADR written; GAP-1 pg2mariadb fix committed + verified against server log
1. MariaDB sync restoration — root cause from L2 (pg2mariadb skip-list fix; crond/journal/mail-spool diagnosis); verify 02:00 cron executes
2. Deploy lastok staleness alert (owner W2; laststart signal + delivery sink)
3. user_groups RLS decision per ADR + WITH CHECK expressions on all RLS tables
4. RLS DDL tenant-extension (add `users` table) lands here, not W5
G3 exit: 02:00 sync runs, lastok <24h; cross-tenant INSERT into every RLS table rejected; simulated lastok>24h and cron failure each fire alert

### W3 — phase-3 watchdog/cron gating
Gate: 0 active calls; container-restart approval; G0 done
1. Watchdog gate: `core show channels count` / exact "Total X channels in use" parsing (avoid header false-positive); verify on live Asterisk 20.21 build
2. `pbx_reload.sh` gated on 0 active calls (switch `concise`→`count` if Asterisk 20 quirk confirmed)
3. `.reload-pending` flag clearing on success + alert-on-stuck-flag
4. "restart deferred N cycles" alert when /health fails with active calls
5. Structured cron logging for ALL jobs; cron-failure alert owned here (resolves 3-way duplication)

### W4 — phase-2b TURN + firewall (PO-gated)
Gate: PO supplies R4 public IP + NAT + CC_TURN_PUBLIC_IP; R12 ceiling in writing; 0 active calls; coturn-reload approval
1. Apply CC_TURN_PUBLIC_IP + coturn external-ip reload (template side only — hand-edited conf stripped on rebuild)
2. Firewall rich rules: 50000-51000/udp LAN source (public zone); WAN 3478 + relay if public intent confirmed
3. Verify old TURN secret rejected; new works (verification only, no re-rotation)
4. R12 capacity sizing confirmation

### W5 — phase-4a fail-closed multi-tenant (inert under flag)
Gate: GAP-1 verified on server; staging defined (PO decision G8); Phase-2B residue cleanup
1. Remove ~15 `|| 1` fail-open fallbacks behind feature flag (runtime.js, server.js, widget)
2. `POST /api/tenants` + auto-provision SIP + DB
3. Extend pg2mariadb converter + RLS DDL for tenant schemas (mirror parity: row count + checksum after tenant-2 creation; spool-vs-DB check)
4. 2-tenant staging: cross-tenant query → 0 rows/404; Socket.IO cross-room dropped; provisioning parity check
G9 exit: staging evidence produced for G10. No activation.

### W6 — phase-4b activation (PO-gated, irreversible)
Gate: G10 PO sign-off based on G9; G6 audit of all active session/JWT sources for tenant_id claim (claim-less → 403/404 immediately)
Flip `tenantResolver` flag; verify tenant_id enforced in prod. Own window.

### W7 — MariaDB 10.x cutover (dedicated window, NOT co-scheduled with W6 or W8)
Gate: G11 scratch-copy validation passed (row counts + checksums vs 5.5); image sourcing decision; pg2mariadb 10.x dialect pass done
Prod cutover with own downtime/dump-window estimate

### W8 — OS migration
CentOS 7.9 → Rocky/Alma 9 (R10); PO timeline; own window

**Prep lanes L1–L6 (day 1, parallel):** L1 doc/hygiene (PGPASSWORD sweep, trust-proxy audit); L2 DB diagnosis (Nov-29 non-execution root cause, pg2mariadb fix, lastok alert design); L3 infra scratch (MariaDB 10.x scratch test, air-gapped images); L4 media prep (firewall draft, R12 read-only, CC_TURN_PUBLIC_IP template draft); L5 automation prep (watchdog gate, cron logging); L6 multi-tenant prep (||1 patch plan, staging decision, GAP-1–GAP-7).

---

## 6. MUST RE-VERIFY (server unreachable)

1. L1/L2/L6 need SSH-read access (lib/loginguard.js + server.js:106 only on server; runtime.js/widget.js NOT in git — P0-4 line numbers from Nov-27 sample may be stale)
2. GAP-1 pg2mariadb fix confirmed against `/var/log/pg2mariadb.log` on server (local diff insufficient)
3. RTCP pairing inference (RTP+1 ≤ 51000) medium-confidence — confirm against live rtp.conf + Asterisk 20.21 docs
4. P0-1 widget endpoint live status (last audit: HTTP 200 returning credentials — NOT fixed live)
5. Container status after 17-day outage unknown

---

## 7. CONSTRAINTS / AGENT PROTOCOL

1. No Write on server without PO approval
2. Backup before every delete/write
3. Restart only when 0 active calls
4. No secrets in chat
5. Do not re-run `docker/init.sh`
6. Brand: Ymax / وای‌مکس
7. READ-ONLY inspection only when it doesn't expose secrets or affect active services
8. DB_PASS rotation and credential rotation require separate PO approval
9. Do not promote MariaDB to primary
10. Do not combine OS migration / MariaDB upgrade / multi-tenant in one window

---

## 8. DOCUMENT INDEX (all in C:\Users\someBody\Desktop\voip-centos\)

| File | Purpose |
|------|---------|
| YMAX-RECOMMENDED-IMPLEMENTATION-ROADMAP.md | Master roadmap + REVISED WORKFLOW (appended 2026-12-18) |
| YMAX-CANONICAL-CURRENT-STATE.md | Consolidated live state (2026-11-29) |
| INDEPENDENT-HANDOFF-AUDIT.md | Master audit (WS-01..WS-09 index) |
| HANDOFF-CLAIM-RECONCILIATION.md | Contradiction matrix |
| RLS-INDEPENDENT-VERIFICATION.md | WS-02 RLS |
| MARIADB-MIRROR-INDEPENDENT-REVIEW.md | WS-03 mirror |
| DATABASE-RECOVERY-READINESS.md | WS-03 recovery |
| P0-SECURITY-INDEPENDENT-REVALIDATION.md | WS-04 P0 |
| TURN-INDEPENDENT-READINESS-REVIEW.md | WS-05 TURN |
| ASTERISK-RTP-INDEPENDENT-REVIEW.md | WS-06 RTP |
| WATCHDOG-AND-CRON-SAFETY-REVIEW.md | WS-07 watchdog/cron |
| MULTI-TENANT-READINESS-INDEPENDENT-ASSESSMENT.md | WS-08 multi-tenant |
| INFRASTRUCTURE-LEGACY-RISK-REVIEW.md | WS-09 legacy risk |
| AGENT-READABLE-STATUS.md | Per-agent status (2026-11-23, partly stale) |
| CURRENT-STATE-RECONCILIATION.md | Evidence-labeled state (2026-11-27) |
| HANDOFF-REPORT-2026-11-29.md | Handoff report (contains redacted PGPASSWORD at old L221) |
| P0-1-WIDGET-CREDENTIAL-REMEDIATION-PLAN.md | P0-1 bug analysis (503 JSON.parse crash) |
| to-ZCode-handoff.md | Agnes→ZCode handoff (2026-11-22) |
| ADR-001-MULTI-TENANT-DB.md | Multi-tenant DB decision record |
| tools/rls_ddl.sql | RLS DDL (8 tables; missing `users` tenant_id) |
| tools/pg2mariadb.py | PG→MariaDB converter (RLS-skip fix pending commit) |

---

## 9. WORKFLOW ARTIFACTS

- Review script: `C:\Users\someBody\Desktop\voip-centos\.claude\ai-docs\96d3cce7-1d94-45c8-a34a-4cdd122ab1f9\workflows\scripts\review-rollout-workflow-wf_989db291-30c.js`
- Full synthesized output: `C:\Users\someBody\AppData\Local\Temp\claude\8280b7cc9c08aff2\96d3cce7-1d94-45c8-a34a-4cdd122ab1f9\tasks\wgkdjkmuc.output` (51.6KB, contains W1–W8 detail, open Po decisions, re-verify list)
- Journal: `...\subagents\workflows\wf_989db291-30c\journal.jsonl`

---

**Bottom line for next agent:** Server unreachable — all work is plan/design mode until SSH to 192.168.250.42 is restored. Start with L1–L6 prep lanes (read-only), then W1 (security) once PO approves G0. Do not combine windows. Record every PGPASSWORD exposure before committing anything.
