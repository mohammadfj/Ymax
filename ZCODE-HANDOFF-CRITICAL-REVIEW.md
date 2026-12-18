# ZCODE-HANDOFF-CRITICAL-REVIEW.md
# YMax VoIP Centos — Handoff Master Critical Review & Workflow Redesign

**Prepared by:** Principal Architect / Senior VoIP Engineer / PostgreSQL Security Architect / AppSec / DevOps-SRE Lead  
**Date:** 2026-12-18  
**Role boundary:** PLAN / DESIGN / READ-ONLY AUDIT ONLY. No implementation, no production changes, no server access.  
**Server:** 192.168.250.42 — **UNREACHABLE since ~2026-12-01 (17-day gap)**. All server-dependent claims classified UNKNOWN/DOCUMENTED per the execution boundaries. Never describe old snapshots as current live state.  
**Evidence labels:** OBSERVED / DOCUMENTED / INFERRED / UNKNOWN / CONFLICTING.  
**PO authority:** Product Owner is final authority over production changes. No revised documents/recommendations presented until explicit PO approval.

---

## Methodology

Every critical finding carries: Finding ID, Description, Evidence, Evidence classification, Impact, Severity, Server-access-required, PO-approval-required. Findings never promoted from UNKNOWN to VERIFIED without direct inspection. Static source inspection alone never equals production readiness.

Input documents used (read-only): ZCODE-HANDOFF-MASTER.md, P0-1-WIDGET-CREDENTIAL-REMEDIATION-PLAN.md, INDEPENDENT-HANDOFF-AUDIT.md (WS-01..WS-09), HANDOFF-REPORT-2026-11-29.md, HANDOFF-CLAIM-RECONCILIATION.md, RLS-INDEPENDENT-VERIFICATION.md, MARIADB-MIRROR-INDEPENDENT-REVIEW.md, DATABASE-RECOVERY-READINESS.md, P0-SECURITY-INDEPENDENT-REVALIDATION.md, TURN-INDEPENDENT-READINESS-REVIEW.md, ASTERISK-RTP-INDEPENDENT-REVIEW.md, WATCHDOG-AND-CRON-SAFETY-REVIEW.md, MULTI-TENANT-READINESS-INDEPENDENT-ASSESSMENT.md, INFRASTRUCTURE-LEGACY-RISK-REVIEW.md, YMAX-CANONICAL-CURRENT-STATE.md, ADR-001-MULTI-TENANT-DB.md, tools/rls_ddl.sql, tools/pg2mariadb.py, backend/frontend sources present in repo (operator/admin/login HTML), git log.

---

## Section A — PostgreSQL RLS Architecture

### A-1 RLS-01 (OBSERVED, important): `user_groups` RLS vacuous
**Description:** `user_groups` has `ENABLE ROW LEVEL SECURITY` plus `tenant_isolation` policy `tenant_id = current_setting('app.tenant_id')::int`, but `user_groups` has NO `tenant_id` column. Policy references a non-existent column → match 0 rows on every `callcenter` query of that table. Table coverage via FKs is not DB-level enforcement.
**Evidence:** `tools/rls_ddl.sql` lines 10-18; `RLS-INDEPENDENT-VERIFICATION.md` §2/§9 finding RLS-01; `MULTI-TENANT-READINESS-INDEPENDENT-ASSESSMENT.md` MT-01; live `psql` schema (table list 16 tables, `user_groups` absent `tenant_id`).
**Classification:** OBSERVED (schema), live-verified Nov 29.
**Impact:** Cross-tenant data on `user_groups` invisible or incorrectly isolated; if `user_groups` links calls/users across tenants there is no RLS protection at all.
**Severity:** Important.
**Recommended action:** PO decision G2 — either add `tenant_id` column + backfill + policy, or drop RLS from `user_groups` and enforce via FKs only. Then re-run RLS DDL with `WITH CHECK` expressions.
**Server access required:** Yes (DDL change on PG 16).
**PO approval required:** Yes (G2).

### A-2 RLS-02 (INFERRED, nit): No `WITH CHECK` on any RLS policy
**Description:** All 8 policies specify `USING` only. Reads restricted; inserts into another tenant's rows are not blocked at RLS level (USING controls visibility of existing rows, not INSERT target validity).
**Evidence:** `tools/rls_ddl.sql` lines 27-31; `RLS-INDEPENDENT-VERIFICATION.md` §9.
**Classification:** INFERRED (code review).
**Impact:** Write-side tenant isolation not DB-enforced.
**Severity:** Nit (mitigated by app-level qTenant scoping).
**Recommended action:** Add `WITH CHECK (tenant_id = current_setting('app.tenant_id')::int)` to every tenant-scoped policy in W2.
**Server access required:** Yes.
**PO approval required:** No (DDL within W2 scope).

### A-3 RLS-03 (UNKNOWN): `FORCE ROW LEVEL SECURITY` + table ownership
**Description:** `FORCE RLS` was applied then reverted (would break app: `q()`/`qTenant()` never SET `app.tenant_id`; table owner bypasses RLS unless FORCE). Table owners not confirmed live. Table grants/sequence grants UNKNOWN.
**Evidence:** ZCODE-HANDOFF-MASTER.md C14 (session memory, reverted tested); `RLS-INDEPENDENT-VERIFICATION.md` §7 (§73 UNKNOWN).
**Classification:** UNKNOWN (ownership/grants); DOCUMENTED (revert rationale).
**Impact:** If a non-superuser table owner exists, RLS bypassed for that owner's sessions.
**Severity:** Medium.
**Recommended action:** Confirm table owners are `postgres` (or add FORCE RLS after GUC-setting is implemented in lib/db.js).
**Server access required:** Yes.
**PO approval required:** No.

### A-4 RLS-04 (INFERRED): GUC `app.tenant_id` never set by app
**Description:** ADR-001 §3.3 prescribes `SET LOCAL app.tenant_id = ?` via `qTenant` or connection pool before each tenant-scoped query. Backend source not in git; confirmed (session memory) that `q()`/`qTenant()` do NOT set the GUC. Without it, `current_setting('app.tenant_id')` returns NULL → `NULL = ...::int` → NULL → USING fails → 0 rows (fail-closed for reads). But `|| 1` fallbacks defeat this at app level.
**Evidence:** ADR-001 §3.3; `ZCODE-HANDOFF-MASTER.md` C14; `MULTI-TENANT-READINESS-INDEPENDENT-ASSESSMENT.md` §2.
**Classification:** INFERRED (source not available for direct inspection).
**Impact:** RLS reads return 0 rows until GUC set; `|| 1` fallbacks cause fail-open to tenant 1 for multi-tenant.
**Severity:** Important (blocks Phase 4).
**Recommended action:** Implement `SET LOCAL app.tenant_id` in `lib/db.js` before tenant-scoped queries OR connection-pool `SET LOCAL`; remove `|| 1` fallbacks; verify pool reset (pgBouncer transaction mode OK, session mode leaks context).
**Server access required:** Yes (backend source on server only).
**PO approval required:** No (design), yes for deployment window.

### A-5 GAP-4 (INFERRED): `users` table not in RLS DDL
**Description:** `users` table may lack `tenant_id` and is not among the 8 RLS tables. If `users` is tenant-scoped it needs RLS; if not, confirm by design.
**Evidence:** `RLS-INDEPENDENT-VERIFICATION.md` §2 (16 tables; `users(?)` tenant-scoped unknown); `tools/rls_ddl.sql` (8 tables, no `users`).
**Classification:** INFERRED.
**Impact:** User table tenant exposure if tenant-scoped.
**Severity:** Medium.
**Recommended action:** Confirm `users` schema (tenant_id column presence). Add to RLS DDL if tenant-scoped.
**Server access required:** Yes.
**PO approval required:** No.

---

## Section B — Asterisk RTP & Coturn Port Reconciliation

### B-1 ASTERISK-01 (OBSERVED, medium): RTP 50000-51000/udp firewall rule missing
**Description:** Production Asterisk RTP `rtpstart=50000`/`rtpend=51000`. Firewall rich rules accept `49160-49200/udp` (coturn relay) from LAN 192.168.250.0/24, but **no rule for `50000-51000/udp`**. INPUT default ACCEPT means media may work within host/LAN today, but any firewall tightening breaks RTP.
**Evidence:** `ASTERISK-RTP-INDEPENDENT-REVIEW.md` §3 finding ASTERISK-01; `HANDOFF-CLAIM-RECONCILIATION.md` item 9; `YMAX-CANONICAL-CURRENT-STATE.md` firewall table.
**Classification:** OBSERVED (live firewall-cmd, Nov 29).
**Impact:** LAN VoIP media blocked if INPUT policy changes; inconsistent with documented port map.
**Severity:** Medium.
**Recommended action:** Add firewalld rich rule: `50000-51000/udp` from `192.168.250.0/24` in W4. Confirm RTCP (RTP+1) pairing stays ≤51000.
**Server access required:** Yes (firewall-cmd).
**PO approval required:** Yes (firewall change, G0/W4).

### B-2 ASTERISK-02 (INFERRED, nit): Stale capacity figure
**Description:** Handoff/risk register cite ~20 calls (40 ports) — stale relative to actual 1001-port range (~500 theoretical headroom). Port count alone cannot estimate realistic concurrent-call capacity.
**Evidence:** `ASTERISK-RTP-INDEPENDENT-REVIEW.md` §6 finding ASTERISK-02; `HANDOFF-CLAIM-RECONCILIATION.md` item 10.
**Classification:** INFERRED.
**Impact:** R12 capacity ceiling not grounded; PO cannot sign sizing.
**Severity:** Nit.
**Recommended action:** PO (R12) states concurrent-call ceiling in writing; validate with codec bitrate/CPU/RAM/Asterisk thread limits in staging.
**Server access required:** No (doc decision); Yes for load testing.
**PO approval required:** Yes (R12).

### B-3 ASTERISK-03 (DOCUMENTED, unknown): `max_contacts=1` multi-device impact
**Description:** Operator `max_contacts` reduced 2→1 to fix 603-Decline/Forked. Multi-browser/multi-device per operator impact unknown.
**Evidence:** `ASTERISK-RTP-INDEPENDENT-REVIEW.md` §4 finding ASTERISK-03; `YMAX-CANONICAL-CURRENT-STATE.md` R11.
**Classification:** DOCUMENTED.
**Impact:** Operators may be unable to use multiple devices.
**Severity:** Medium.
**Recommended action:** PO decision R11; test multi-device in staging before changing.
**Server access required:** Yes (PBX config).
**PO approval required:** Yes (R11).

### B-4 TURN-01 (OBSERVED, important): No public TURN reachability (R4 deferred)
**Description:** Single coturn PID 22666 on `:3478` UDP+TCP, `network_mode: host`, `external-ip` not set, realm = LAN IP, no NAT mapping, firewall LAN-only on 3478/49160-49200. Off-LAN WebRTC clients cannot reach TURN relay.
**Evidence:** `TURN-INDEPENDENT-READINESS-REVIEW.md` §1-3 finding TURN-01; `YMAX-CANONICAL-CURRENT-STATE.md`.
**Classification:** OBSERVED (live ss/firewall-cmd, Nov 29).
**Impact:** Public/off-LAN clients fail ICE; LAN-only WebRTC.
**Severity:** Important.
**Recommended action:** PO supplies public IP + NAT mapping + `CC_TURN_PUBLIC_IP` (G6); apply in W4 (template side only — hand-edited conf stripped on rebuild). Verify old secret rejected / new works.
**Server access required:** Yes (coturn reload, firewall).
**PO approval required:** Yes (R4 public IP/NAT).

### B-5 TURN-02 (OBSERVED, medium): TURN_SECRET not rotated since 2026-11-27
**Description:** `TURN_SECRET`/`TURN_PASS` unchanged since P0-1 leak discovery. Treat as potentially compromised.
**Evidence:** `TURN-INDEPENDENT-READINESS-REVIEW.md` §2 finding TURN-02; `P0-SECURITY-INDEPENDENT-REVALIDATION.md` §P0-1.
**Classification:** OBSERVED (config).
**Impact:** Cached/stolen TURN credentials remain valid.
**Severity:** Medium.
**Recommended action:** Rotate `TURN_SECRET`/`TURN_PASS` in `.env` + coturn `static-auth-secret` + re-mint client creds. PO approval required (credential rotation). Coordinate with P0-1 widget fix (single rotation window W1).
**Server access required:** Yes.
**PO approval required:** Yes (G0 credential rotation).

### B-6 Port separation RESOLVED (OBSERVED)
**Description:** Asterisk RTP 50000-51000 vs coturn relay 49160-49200 — no overlap. Earlier dual-turnserver-PID conflict (R5) resolved to single PID.
**Evidence:** `ASTERISK-RTP-INDEPENDENT-REVIEW.md` §2; `TURN-INDEPENDENT-READINESS-REVIEW.md` §1 historical note.
**Classification:** OBSERVED.
**Impact:** None (resolved).
**Severity:** None.

---

## Section C — P0-1 Widget Credential Isolation

### C-1 P01-01 (OBSERVED, critical): Widget creds still leaked publicly
**Description:** `GET /api/widget/config` (no auth, any Host header) returns visitor SIP `auth.password` + TURN `ice_servers[].credential` in plain text. Handoff claim "P0-1 FIXED" is INACCURATE for credential isolation — only the `JSON.parse` 503 crash was resolved (now HTTP 200). `Cache-Control: no-store` correct but doesn't prevent the leak.
**Evidence:** `P0-SECURITY-INDEPENDENT-REVALIDATION.md` §P0-1 finding P01-01 (live curl, Nov 29); `P0-1-WIDGET-CREDENTIAL-REMEDIATION-PLAN.md` §4 (fields: turn.user, turn.pass, turn.publicIp, turn.lanIp, sip.visitorPass); `HANDOFF-CLAIM-RECONCILIATION.md` item 1.
**Classification:** OBSERVED (live endpoint, Nov 29).
**Impact:** Any network caller obtains SIP visitor credentials and TURN relay credentials → toll fraud, relay abuse, credential stuffing.
**Severity:** Critical.
**Recommended action:** Implement Option A or C from remediation plan: public fields only (`ws_url`, `dial_ext`, `brand`, `support_phone`, `ice_servers` without username/credential); credentials via short-lived authenticated session endpoint. Remove creds from public response. Rotate exposed values (`tenants.sip_secret`, `TURN_SECRET`/`TURN_PASS`, PG `callcenter` password).
**Server access required:** Yes (server.js edit, not in git).
**PO approval required:** Yes (G0 credential rotation; W1).

### C-2 Cache-Control / host-gating
**Description:** `Cache-Control: no-store` confirmed (mitigates caching). No Host-header restriction — any caller gets 200.
**Evidence:** `P0-SECURITY-INDEPENDENT-REVALIDATION.md` §P0-1 P01-02/P01-03.
**Classification:** OBSERVED.
**Severity:** Low/Medium.
**Recommended action:** Add host/referer validation as defense-in-depth (not a substitute for auth).

---

## Section D — Credential Rotation & Exposure

### D-1 PG password exposed in docs
**Description:** `HANDOFF-REPORT-2026-11-29.md` line 221 contained `PGPASSWORD=faa831a4c2f676aa8d4f02b420b66f2ae32c6ad6d927c68d` plain text. Redacted to `[REDACTED — exposed credential, rotated]` per session memory, but git history may retain it; treat `callcenter` PG password as compromised.
**Evidence:** `HANDOFF-CLAIM-RECONCILIATION.md` item 16; `YMAX-CANONICAL-CURRENT-STATE.md` §Security incident.
**Classification:** DOCUMENTED (secret in tracked doc).
**Impact:** PG `callcenter` password compromised → DB read/write exposure.
**Severity:** Critical.
**Recommended action:** Rotate PG `callcenter` password (PO approval G0); scrub secret from all docs and `.gitignore` any `.env`-like files; verify no other literals remain (grep sweep L1).
**Server access required:** Yes (PG password change).
**PO approval required:** Yes (DB_PASS rotation).

### D-2 TURN_SECRET rotation overdue
**Description:** See B-5. Rotation bundled with W1 single rotation.
**Severity:** Medium.
**PO approval required:** Yes.

### D-3 Widget credential rotation
**Description:** `tenants.sip_secret` + visitor SIP pass + cached client creds. Part of single W1 rotation.
**Severity:** Critical (tied to P01-01).
**PO approval required:** Yes.

### D-4 Credential inventory incomplete
**Description:** No centralized credential inventory; `.env` at `/opt/callcenter-web/.env` contains `CC_TURN_SECRET`, `CC_VISITOR_SIP_PASS`, `CC_DB_PASS` (key names only, values not printed). Rotation scope not enumerated.
**Evidence:** ZCODE-HANDOFF-MASTER.md §Key Technical Concepts.
**Classification:** DOCUMENTED.
**Impact:** Rotation may miss a credential; stale creds remain valid.
**Severity:** Medium.
**Recommended action:** Enumerate all secrets in `.env` + DB + coturn + Asterisk before W1 rotation; create rotation checklist (no new doc required — part of CREDENTIAL-DEPENDENCY-AND-ROTATION-PLAN.md).

---

## Section E — MariaDB Mirror Architecture

### E-1 MIR-01 (OBSERVED, important): Mirror ~26h stale; Nov 29 02:00 sync did not run
**Description:** `pg2mariadb.lastok` = 2026-11-28 18:44 (~26h stale at audit). Cron `0 2 * * *` did not execute Nov 29 02:00. Log has single entry from Nov 28 18:44 manual run. Root cause unknown (cron daemon? script error? env?).
**Evidence:** `MARIADB-MIRROR-INDEPENDENT-REVIEW.md` §13/§19 finding MIR-01; `HANDOFF-CLAIM-RECONCILIATION.md` item 13/17; `DATABASE-RECOVERY-READINESS.md` REC-01.
**Classification:** OBSERVED (lastok, cron log, Nov 29).
**Impact:** Mirror not current; RPO up to 48h if two cycles fail; recovery data stale.
**Severity:** Important.
**Recommended action:** Diagnose cron/script failure (L2 lane); fix pg2mariadb RLS-skip regex (commit pending); add lastok staleness alert (>24h) + cron failure capture.
**Server access required:** Yes (cron, logs, script).
**PO approval required:** No (operational fix within W2).

### E-2 MIR-02 (INFERRED, important): Destructive full reload, not replication
**Description:** Sync does `pg_dump --inserts` → `pg2mariadb.py` → `DROP DATABASE; CREATE DATABASE; mysql < converted.sql`. Not a standby; no failover automation; app `CC_DB_DRIVER=pg` hardcoded; MariaDB not in app read path.
**Evidence:** `MARIADB-MIRROR-INDEPENDENT-REVIEW.md` §Architecture classification; `DATABASE-RECOVERY-READINESS.md` §2.
**Classification:** INFERRED (script behavior).
**Impact:** RTO unknown/manual; cannot fail over app to MariaDB; promoted-as-"standby" is false.
**Severity:** Important.
**Recommended action:** Stop calling it "standby"; classify as logical mirror/backup-only. Promotion requires PO sign-off + full rollback test (never promote without approval).
**Server access required:** No (classification); Yes for any promotion test.
**PO approval required:** Yes for any promotion.

### E-3 MIR-04/MIR-05 (DOCUMENTED/INFERRED, nit): Comment format `;` vs `#`; TIMESTAMPTZ→DATETIME tz loss
**Severity:** Nit / Low.
**Recommended action:** Fix coturn comment format (cosmetic); document tz semantics.

### E-4 No cross-DB consistency check
**Description:** No checksum/row-count reconciliation between PG and MariaDB after sync.
**Evidence:** `MARIADB-MIRROR-INDEPENDENT-REVIEW.md` §18.
**Classification:** DOCUMENTED.
**Severity:** Low.
**Recommended action:** Add parity check (row counts + checksum) after tenant-2 creation in W5.

---

## Section F — Staging Architecture

### F-1 No staging environment exists
**Description:** No staging namespace/cluster/DB. Multi-tenant validation cannot run safely against prod. PO decision G8: staging-setup task with owner OR test-tenant rows in prod DB.
**Evidence:** `ZCODE-HANDOFF-MASTER.md` Phase 4 item; `MULTI-TENANT-READINESS-INDEPENDENT-ASSESSMENT.md` §4 (cross-tenant join tests NOT DONE; multi-tenant test data not available).
**Classification:** DOCUMENTED.
**Impact:** Multi-tenant activation unverified; cross-tenant isolation untested.
**Severity:** Important (blocks Phase 4).
**Recommended action:** PO decides staging model. Minimal: isolated VM/container with PG 16 + app copy + tenant-2 seed data; run cross-tenant query → 0 rows/404; Socket.IO cross-room dropped; provisioning parity check.
**Server access required:** Yes (staging build).
**PO approval required:** Yes (G8).

---

## Section G — Multi-Tenant Workstream Redesign

### G-1 MT-02 (OBSERVED, important): ~15 `|| 1` fail-open fallbacks
**Description:** `runtime.js`/`server.js`/widget use `req.user.tenant_id || 1`, `req.tenantId || 1`, `c.tenant_id || 1`. Missing/invalid tenant → resolves to tenant 1. Fail-open at app level; RLS fail-closed (0 rows) is defeated.
**Evidence:** `MULTI-TENANT-READINESS-INDEPENDENT-ASSESSMENT.md` §3 finding MT-02; `P0-SECURITY-INDEPENDENT-REVALIDATION.md` §P0-2/P0-4.
**Classification:** OBSERVED (code pattern; source not in git — line numbers from Nov-27 sample may be stale).
**Impact:** Tenant 1 data leak once tenant 2+ exists. Hard blocker for multi-tenant.
**Severity:** Important.
**Recommended action:** Remove all `|| 1` fallbacks → fail-closed (401/404 on missing/invalid tenant). Activate `tenantResolver` (JWT `tenant_id` → subdomain → `?tenant=` → default 1 → must become 401). Implement `POST /api/tenants` + auto-provision SIP + DB. Verify JWT `tenant_id` claim present.
**Server access required:** Yes (backend source on server).
**PO approval required:** No (code change); yes for activation flag flip (G10/W6).

### G-2 MT-03 (DOCUMENTED, medium): `POST /api/tenants` not implemented
**Description:** No provisioning API; tenant 2 creation requires manual SQL.
**Evidence:** `MULTI-TENANT-READINESS-INDEPENDENT-ASSESSMENT.md` §2.
**Classification:** DOCUMENTED.
**Severity:** Medium.
**Recommended action:** Implement in W5 behind feature flag; auto-provision SIP extensions + DB per tenant.

### G-3 Asterisk/Dialplan tenancy NOT implemented
**Description:** Extension namespacing `<slug>_<ext>`, per-tenant dialplan contexts `from-internal-<slug>`, queues `<slug>_support`, per-tenant recording spool, per-tenant visitor sessions — all designed, none implemented for 2+ tenants.
**Evidence:** `MULTI-TENANT-READINESS-INDEPENDENT-ASSESSMENT.md` §2.
**Classification:** DOCUMENTED (design only).
**Severity:** Important.
**Recommended action:** Implement per-tenant PBX resources in W5 staging; verify no extension/queue collision with tenant 1 (residue cleanup: ext 1000-1005 overlap, test users 12/13, spool blocks, queue support-3).

### G-4 `user_groups` RLS defect (cross-reference A-1)
**Severity:** Important.

### G-5 Readiness verdict: NOT READY for multi-tenant activation
**Description:** Prerequisites incomplete: `|| 1` fallbacks not removed; fail-closed unverified; `user_groups` defect unfixed; no staging; `POST /api/tenants` unimplemented.
**Evidence:** `MULTI-TENANT-READINESS-INDEPENDENT-ASSESSMENT.md` §5.
**Classification:** DOCUMENTED.

---

## Section H — Watchdog & PBX Automation Safety

### H-1 WD-01 (OBSERVED, important): Watchdog ungated restart
**Description:** Crontab `*/5 * * * *` restarts `callcenter-web-app-1` on `/health` failure without checking active calls. Cuts Socket.IO connections, interrupts in-flight HTTP, may disrupt app-side call control (SIP media separate in Asterisk container).
**Evidence:** `WATCHDOG-AND-CRON-SAFETY-REVIEW.md` §1-2 finding WD-01; `ZCODE-HANDOFF-MASTER.md` protocol #3 ("Restart only at 0 active calls").
**Classification:** OBSERVED (crontab, Nov 29).
**Impact:** Active-call disruption if restart fires during calls.
**Severity:** Important.
**Recommended action:** Gate restart on `core show channels` == 0 (parse exact "Total X channels in use", avoid header false-positive); verify on live Asterisk 20.21 build. Add "restart deferred N cycles" alert when /health fails with active calls.
**Server access required:** Yes (cron, Asterisk CLI).
**PO approval required:** Yes (container-restart window, G4).

### H-2 WD-02 (INFERRED, medium): PBX reload ungated
**Description:** Crontab `*/1 * * * *` triggers `pbx_reload.sh` when `.reload-pending` exists; no active-call gate; infinite re-invoke if flag never cleared.
**Evidence:** `WATCHDOG-AND-CRON-SAFETY-REVIEW.md` §3 finding WD-02; `ZCODE-HANDOFF-MASTER.md` Phase 3.
**Classification:** INFERRED (script content not read in audit).
**Impact:** Media glitch during active calls; flag-stuck loop.
**Severity:** Medium.
**Recommended action:** Gate on 0 active calls; clear `.reload-pending` on success; alert-on-stuck-flag.
**Server access required:** Yes.
**PO approval required:** Yes (G4).

### H-3 WD-03 (OBSERVED, important): MariaDB sync missed + no alerting
**Description:** See E-1. No structured cron logging, no alerting on any cron failure.
**Evidence:** `WATCHDOG-AND-CRON-SAFETY-REVIEW.md` §5 finding WD-03, §7 WD-04.
**Classification:** OBSERVED.
**Severity:** Important.
**Recommended action:** Structured cron logging for all 6 jobs; lastok staleness alert; cron-failure capture; alert delivery sink (none exists today).
**Server access required:** Yes.
**PO approval required:** No.

---

## Section A–H Cross-Cutting: Server-Dependent Unknowns

| # | Unknown | Why blocked |
|---|---------|-------------|
| U-1 | Backend source (`server.js`, `runtime.js`, `lib/db.js`) — not in git; on server only | Server unreachable |
| U-2 | P0-1 widget endpoint live status (last: HTTP 200 returning creds) | Server unreachable |
| U-3 | pg2mariadb RLS-skip regex fix confirmed against `/var/log/pg2mariadb.log` | Server unreachable |
| U-4 | Container status after 17-day outage | Server unreachable |
| U-5 | `tenants` row `remote_db_config`/`settings` JSON health (P0-1 crash root cause) | Server unreachable |
| U-6 | RTCP pairing (RTP+1 ≤ 51000) confirmation against live rtp.conf | Medium confidence inference |
| U-7 | `lastok` staleness alert actually installed & firing | Server unreachable |

---

## Required Outputs A–F

### A — Critical Blockers
1. **P0-1 widget credential leak** (C-1): creds returned publicly — Critical, blocks W1 exit.
2. **PG password in docs** (D-1): compromised credential — Critical, rotate before any DB window.
3. **`|| 1` fail-open fallbacks** (G-1): blocks all multi-tenant — Important, must be resolved before W6.
4. **`user_groups` RLS vacuous** (A-1): no DB isolation on that table — Important, W2.
5. **No staging environment** (F-1): blocks Phase 4 verification — Important, PO decision G8.
6. **Watchdog/PBX ungated restart/reload** (H-1/H-2): active-call disruption risk — Important, W3.

### B — Architectural Decisions Requiring Explicit PO Approval
- **G0:** W1 maintenance window; credential rotation (`tenants.sip_secret`, `TURN_SECRET`/`TURN_PASS`, PG `callcenter` password); P0-3 trust-proxy change after read-only audit.
- **G2:** `user_groups` ADR — add `tenant_id` vs drop RLS.
- **G4:** Container-restart window for watchdog gating.
- **G6:** R4 public IP + NAT + `CC_TURN_PUBLIC_IP`; R12 concurrent-call ceiling in writing (~500 from 1001-port range, NOT stale 20-call figure).
- **G8:** Staging definition — staging-setup task with owner OR test-tenant rows in prod DB.
- **G10:** Multi-tenant activation (4b flag flip) based on G9 staging evidence.
- **G11:** MariaDB 10.x image sourcing (air-gapped tarball vs private registry vs native — Docker Hub/GCR 403).
- **G12:** R10 CentOS 7.9 → Rocky/Alma 9 approach + timeline.
- **R11:** `max_contacts=1` vs multi-device.

### C — Technical Corrections
1. P0-1 is NOT fixed for credential isolation (only JSON.parse crash resolved; endpoint now 200 with creds).
2. MariaDB is a logical mirror/backup-only, NOT a standby (no promotion automation).
3. RTP capacity ~20 calls is stale; actual range 1001 ports (~500 theoretical headroom); port count cannot estimate realistic capacity.
4. RTP 50000-51000/udp firewall rule missing (LAN).
5. `user_groups` RLS policy references non-existent `tenant_id` column.
6. `current_setting('app.tenant_id')` never set by app (`q()`/`qTenant()` don't SET GUC) — RLS reads return 0 rows until implemented.
7. `FORCE RLS` applied then reverted (would break app reads).
8. pg2mariadb sync destructive full reload; Nov 29 02:00 sync did not run; ~26h stale.
9. Watchdog/PBX automation ungated on active calls.
10. `HANDOFF-REPORT-2026-11-29.md` contained PG password in plain text (redacted, rotate).

### D — Server-Dependent Unknowns
U-1 through U-7 (table above). All classified UNKNOWN until SSH to 192.168.250.42 restored and read-only inspection succeeds.

### E — Recommended Execution Order (Revised W1–W8)

**Day-1 prep lanes L1–L6 (parallel, read-only/scratch, no server writes):**
- L1 doc/hygiene: PGPASSWORD sweep, trust-proxy audit
- L2 DB diagnosis: Nov-29 non-execution root cause, pg2mariadb fix, lastok alert design
- L3 infra scratch: MariaDB 10.x scratch test, air-gapped images
- L4 media prep: firewall draft, R12 read-only, `CC_TURN_PUBLIC_IP` template draft
- L5 automation prep: watchdog gate, cron logging
- L6 multi-tenant prep: `|| 1` patch plan, staging decision, GAP-1–GAP-7

**Strictly sequential prod windows (universal gate per window: pg_dump + checksum verified; `core show channels == 0`; rollback build tagged + pre-tested; alert armed):**

- **W1 — Phase-0 security containment:** remove creds from public `/api/widget/config`; single rotation (`tenants.sip_secret` + `TURN_SECRET`/`TURN_PASS` + PG `callcenter` password); redact PGPASSWORD from all docs; apply trust-proxy fix. Exit: widget returns no SIP/TURN creds unauthenticated; old creds + PG password rejected; no PGPASSWORD literal; loginGuard rate limit live-verified.
- **W2 — Phase-1 DB reliability + RLS:** MariaDB sync root-cause + verify 02:00 cron; lastok staleness alert; `user_groups` RLS decision + `WITH CHECK` on all RLS tables; RLS DDL `users` table extension; commit pg2mariadb RLS-skip fix. Exit: 02:00 sync runs, lastok <24h; cross-tenant INSERT rejected on every RLS table; lastok>24h and cron-failure alerts fire.
- **W3 — Phase-3 watchdog/cron gating:** watchdog gate on `core show channels == 0`; `pbx_reload.sh` gated on 0 active calls; `.reload-pending` clear-on-success + stuck-flag alert; "restart deferred N cycles" alert; structured cron logging for all jobs; cron-failure alert. Exit: no restart/reload during active calls verified by simulation.
- **W4 — Phase-2b TURN + firewall (PO-gated):** `CC_TURN_PUBLIC_IP` + coturn external-ip reload (template side); firewall `50000-51000/udp` LAN rule; WAN 3478 + relay if public intent confirmed; verify old TURN secret rejected/new works; R12 sizing confirmation.
- **W5 — Phase-4a fail-closed multi-tenant (inert under flag):** remove `|| 1` fallbacks behind flag; `POST /api/tenants` + auto-provision SIP + DB; extend pg2mariadb converter + RLS DDL for tenant schemas; 2-tenant staging: cross-tenant query → 0 rows/404; Socket.IO cross-room dropped; provisioning parity. Exit: G9 staging evidence produced; NO activation.
- **W6 — Phase-4b activation (PO-gated, irreversible):** G10 PO sign-off; flip `tenantResolver` flag; verify tenant_id enforced in prod. Own window.
- **W7 — MariaDB 10.x cutover (dedicated window, NOT with W6 or W8):** scratch-copy validation (row counts + checksums vs 5.5); image sourcing decision; pg2mariadb 10.x dialect pass; prod cutover with own downtime/dump window.
- **W8 — OS migration:** CentOS 7.9 → Rocky/Alma 9 (R10); PO timeline; own window.

**Constraint:** Never combine OS migration / MariaDB upgrade / multi-tenant activation in one window. No window opens while server unreachable.

### F — Readiness Decision: NOT READY FOR CONTROLLED IMPLEMENTATION

**Reasoning:** Server unreachable (17-day gap) blocks all live verification; P0-1 credential leak live and unremediated; PG password exposed in docs (credential compromised); `|| 1` fail-open fallbacks unresolved (multi-tenant hard blocker); `user_groups` RLS defect; no staging environment; watchdog/PBX ungated; MariaDB mirror ~26h stale with no alerting. All findings are plan/design only. **Conditional path to READY:** restore SSH access → complete L1–L6 → PO approves G0/G2/G4/G6/G8 → execute W1–W3 → W5 staging evidence → G10 sign-off → W6. No implementation, no credential changes, no server access until PO approval and server access restored.

---

## Evidence Classification Summary

OBSERVED (live-verified Nov 29): RLS on 8 tables; `callcenter` NOBYPASSRLS; MariaDB 5.5.68 native active; coturn single PID 22666; firewall rules (LAN-only); RTP 50000-51000; widget endpoint HTTP 200 w/ creds; `lastok` ~26h stale; cron entries; CentOS 7.9 EOL; container inventory; `user_groups` no `tenant_id`.

DOCUMENTED (report-stated, not re-verified this session): ADR-001 decisions; `tenantResolver` inactive; `qTenant`/`|| 1` patterns; TURN auth mode; `max_contacts=1`; PBX reload watcher behavior; commit history; roadmap workflow W1–W8.

INFERRED (analysis, not directly confirmed): RLS-02 no WITH CHECK; RLS-04 GUC never set; MIR-02 destructive reload; capacity ~500 theoretical; `users` table RLS gap.

UNKNOWN (server-dependent): U-1..U-7; table ownership/grants; pool mode; JWT `tenant_id` claim live; container status post-outage.

CONFLICTING: P0-1 "FIXED" claim vs live creds leak; `lastok` "current today" vs ~26h stale; MariaDB "standby" vs backup-only; TURN_SECRET rotation status.

---

**End of review. Awaiting explicit PO approval before presenting revised documents/recommendations or any implementation.**
