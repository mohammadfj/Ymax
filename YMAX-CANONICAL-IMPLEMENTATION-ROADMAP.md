# YMAX-CANONICAL-IMPLEMENTATION-ROADMAP.md
# YMax VoIP Centos — Canonical Implementation Roadmap (Revised W1–W8)

**Status:** PROPOSED — awaiting PO approval  
**Date:** 2026-12-18  
**Mode:** PLAN/DESIGN/READ-ONLY. No implementation without PO approval + server access.  
**Server:** 192.168.250.42 UNREACHABLE since ~2026-12-01 (17-day gap).  
**New vs revised:** Revised workflow (supersedes HANDOFF-REPORT-2026-11-29.md §5 "All PO-authorized work executed"). Existing reports preserved; this roadmap does not overwrite them.

---

## Readiness decision: NOT READY FOR CONTROLLED IMPLEMENTATION

**Reasoning:** Server unreachable (blocks all live verification); P0-1 widget credential leak live and unremediated; PG `callcenter` password exposed in docs (credential compromised); `|| 1` fail-open fallbacks unresolved (multi-tenant hard blocker); `user_groups` RLS vacuous; no staging environment; watchdog/PBX ungated on active calls; MariaDB mirror ~26h stale with no alerting. All findings plan/design only.

**Conditional path to READY:** restore SSH → complete L1–L6 prep → PO approves G0/G2/G4/G6/G8 → execute W1–W3 → W5 staging evidence → G10 sign-off → W6. No implementation, no credential changes, no server access until PO approval and server access restored.

---

## Day-1 prep lanes L1–L6 (parallel, read-only/scratch, no server writes)

| Lane | Content |
|---|---|
| L1 | Doc/hygiene: PGPASSWORD sweep across all docs; trust-proxy audit |
| L2 | DB diagnosis: Nov-29 sync non-execution root cause; pg2mariadb RLS-skip regex fix; lastok alert design |
| L3 | Infra scratch: MariaDB 10.x scratch test; air-gapped image sourcing (Docker Hub/GCR 403) |
| L4 | Media prep: firewall draft for 50000-51000/udp; R12 read-only capacity math; `CC_TURN_PUBLIC_IP` template draft |
| L5 | Automation prep: watchdog gate design; cron logging design |
| L6 | Multi-tenant prep: `|| 1` patch plan; staging decision (G8); GAP-1–GAP-7 inventory |

---

## Universal per-window gate (every W1–W8)

1. `pg_dump` completed + checksum verified.
2. `core show channels == 0` (0 active calls).
3. Rollback build tagged + pre-tested.
4. Alert armed for the window's jobs.
5. PO approval recorded for that window's gate.

**No window opens without all five. No window opens while server unreachable.**

---

## Revised ordered workflow (strictly sequential prod windows)

| Window | Phase | Content | PO gate |
|---|---|---|---|
| W1 | Phase-0 security containment | Remove SIP/TURN creds from public `/api/widget/config`; serve via short-lived authenticated session endpoint; single rotation (`tenants.sip_secret` + `TURN_SECRET`/`TURN_PASS` + PG `callcenter` password); redact PGPASSWORD from all 3 docs; apply trust-proxy fix | G0 |
| W2 | Phase-1 DB reliability + RLS | MariaDB sync root-cause + verify 02:00 cron; lastok staleness alert (>24h); `user_groups` RLS decision per ADR + `WITH CHECK` on all RLS tables; RLS DDL `users` table extension (if tenant-scoped); commit pg2mariadb RLS-skip fix | G2 |
| W3 | Phase-3 watchdog/cron gating | Watchdog gate on `core show channels == 0`; `pbx_reload.sh` gated on 0 active calls; `.reload-pending` clear-on-success + stuck-flag alert; "restart deferred N cycles" alert; structured cron logging for all 6 jobs; cron-failure alert | G4 |
| W4 | Phase-2b TURN + firewall | `CC_TURN_PUBLIC_IP` + coturn external-ip reload (template side only); firewall `50000-51000/udp` LAN rule; WAN 3478 + relay if public intent confirmed; verify old TURN secret rejected/new works; R12 concurrent-call ceiling in writing (~500 from 1001-port range, NOT stale 20-call figure); `max_contacts` decision | G6, R11 |
| W5 | Phase-4a fail-closed multi-tenant (inert under flag) | Remove `|| 1` fallbacks behind feature flag; `POST /api/tenants` + auto-provision SIP + DB; extend pg2mariadb converter + RLS DDL for tenant schemas; 2-tenant staging: cross-tenant query → 0 rows/404; Socket.IO cross-room dropped; provisioning parity; Phase-2B residue cleanup | G8; exit G9 evidence — NO activation |
| W6 | Phase-4b activation | G10 PO sign-off based on G9; flip `tenantResolver` flag; verify `tenant_id` enforced in prod; audit all JWT/session sources for `tenant_id` claim (claim-less → 403/404) | G10 (irreversible) |
| W7 | MariaDB 10.x cutover | Scratch-copy validation (row counts + checksums vs 5.5); image sourcing decision; pg2mariadb 10.x dialect pass; prod cutover with own downtime/dump window | G11 |
| W8 | OS migration | CentOS 7.9 → Rocky/Alma 9; PO timeline; own window | G12 |

**Constraints:** Never combine W6/W7/W8 with each other or any other window. One risk-domain per window. No production changes while server unreachable.

---

## W1 exit criteria (security)

- Widget `/api/widget/config` returns no SIP/TURN creds unauthenticated.
- Old creds + PG password confirmed rejected after rotation.
- No PGPASSWORD literal anywhere in docs.
- `loginGuard` rate limit live-verified.

## W2 exit criteria (DB/RLS)

- 02:00 sync runs; `lastok` < 24h.
- Cross-tenant INSERT rejected on every RLS table.
- Simulated `lastok` > 24h and cron failure each fire alert.

## W3 exit criteria (automation)

- No restart/reload during active calls (verified by simulation).
- Stuck-flag and deferred-cycles alerts fire.

## W4 exit criteria (media/TURN)

- Firewall `50000-51000/udp` LAN rule present.
- Old TURN secret rejected; new works.
- R12 ceiling in writing.

## W5 exit criteria (multi-tenant prep)

- G9 staging evidence: cross-tenant isolation verified in staging.
- NO activation.

## W6 exit criteria (activation)

- `tenantResolver` ON; `tenant_id` enforced in prod.
- Irreversible — PO sign-off only.

## W7 exit criteria (MariaDB)

- Scratch-copy parity passed; 10.x cutover complete.

## W8 exit criteria (OS)

- CentOS 7.9 → Rocky/Alma 9 complete; all services re-verified.

---

## Critical blockers (must resolve before any window)

| ID | Blocker | Severity |
|---|---|---|
| B1 | P0-1 widget credential leak (creds public) | Critical |
| B2 | PG `callcenter` password exposed in docs (compromised) | Critical |
| B3 | `|| 1` fail-open fallbacks unresolved | Important (multi-tenant blocker) |
| B4 | `user_groups` RLS vacuous (no `tenant_id`) | Important |
| B5 | No staging environment | Important (Phase 4 blocker) |
| B6 | Watchdog/PBX ungated on active calls | Important |
| B7 | MariaDB mirror ~26h stale, no alerting | Important |

---

## Architectural decisions requiring explicit PO approval

G0, G2, G4, G6, G8, G10, G11, G12, R11 (full detail in YMAX-PRODUCTION-CHANGE-CONTROL.md §3).

---

## Technical corrections (vs prior handoff claims)

1. P0-1 NOT fixed for credential isolation (only JSON.parse crash resolved; endpoint now HTTP 200 with creds).
2. MariaDB is a logical mirror/backup-only, NOT a standby (no promotion automation).
3. RTP capacity ~20 calls is stale; actual range 1001 ports (~500 theoretical headroom); port count cannot estimate realistic capacity.
4. RTP 50000-51000/udp firewall rule missing (LAN).
5. `user_groups` RLS policy references non-existent `tenant_id` column.
6. `current_setting('app.tenant_id')` never set by app (`q()`/`qTenant()` don't SET GUC) — RLS reads return 0 rows until implemented.
7. `FORCE RLS` applied then reverted (would break app reads).
8. pg2mariadb sync destructive full reload; Nov 29 02:00 sync did not run; ~26h stale.
9. Watchdog/PBX automation ungated on active calls.
10. `HANDOFF-REPORT-2026-11-29.md` contained PG password in plain text (redacted; rotate).

---

## Server-dependent unknowns (U-1..U-21)

U-1 Backend source (`server.js`, `runtime.js`, `lib/db.js`) — not in git, on server only  
U-2 Widget endpoint live status post-outage  
U-3 pg2mariadb RLS-skip fix confirmed against `/var/log/pg2mariadb.log`  
U-4 Container status after 17-day outage  
U-5 `tenants` row `remote_db_config`/`settings` JSON health  
U-6 RTCP pairing (RTP+1 ≤ 51000) confirmation  
U-7 `lastok` staleness alert actually installed & firing  
U-8 Whether any component still uses 10000-10199  
U-9 Container/DB status post-outage (Asterisk CLI available?)  
U-10 Live `rtp.conf` content post-outage  
U-11 Production hardware CPU/RAM  
U-12 Production codec mix  
U-13 `server.js` `/api/widget/config` exact line numbers (stale)  
U-14 `.env` contents / key names post-outage  
U-15 JWT signing key (C5) existence and location  
U-16 coturn reload method (HUP vs config reload vs restart)  
U-17 `lib/db.js` MariaDB translation layer — unverified  
U-18 JWT `tenant_id` claim presence on live requests  
U-19 `pbx_reload.sh` content — whether it already gates on calls  
U-20 Asterisk 20.21 `core show channels` output format on live build  
U-21 Alert delivery mechanism choice (PO decision)  

---

## Revision history

| Version | Date | Change |
|---|---|---|
| 1.0 | 2026-12-18 | Initial revised W1–W8 roadmap (this document) |

Supersedes HANDOFF-REPORT-2026-11-29.md §5 "upcoming stages" claims. Existing reports preserved unchanged.

---

**Awaiting explicit PO approval before presenting revised documents/recommendations or any implementation. No production window may open until SSH to 192.168.250.42 is restored.**
