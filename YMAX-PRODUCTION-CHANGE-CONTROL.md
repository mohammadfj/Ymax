# YMAX-PRODUCTION-CHANGE-CONTROL.md
# Production Change Management (YMax)

**Status:** PROPOSED — policy  
**Date:** 2026-12-18  
**Mode:** PLAN/POLICY. No production changes without PO approval + server access.  
**Server:** 192.168.250.42 UNREACHABLE since ~2026-12-01. No production window may open until SSH restored.

---

## 1. Authority

Product Owner (PO) is final authority over production changes. No agent or engineer may execute a production change without explicit PO approval for that window. This document defines the change-control framework; PO signs each gate (G0–G12).

---

## 2. Standing constraints (never waived)

1. No Write on server without PO approval.
2. Backup before every delete/write (`pg_dump` + checksum verified).
3. Restart only when 0 active calls (`core show channels == 0`).
4. No secrets in chat / output.
5. Do not re-run `docker/init.sh`.
6. Brand: Ymax / وای‌مکس.
7. Read-only inspection only when it doesn't expose secrets or affect active services.
8. DB_PASS rotation and credential rotation require separate PO approval.
9. Do not promote MariaDB to primary.
10. Do not combine OS migration / MariaDB upgrade / multi-tenant activation in one window.
11. No production window while server unreachable.
12. One risk-domain per window (no combining unrelated changes).

---

## 3. PO gates and decisions

| Gate | Decision needed | Window |
|---|---|---|
| G0 | W1 maintenance window; credential rotation (`tenants.sip_secret`, `TURN_SECRET`/`TURN_PASS`, PG `callcenter` password); P0-3 trust-proxy after read-only audit | W1 |
| G2 | `user_groups` ADR: add `tenant_id` vs drop RLS | W2 |
| G4 | Container-restart window for watchdog gating | W3 |
| G6 | R4 public IP + NAT + `CC_TURN_PUBLIC_IP`; R12 concurrent-call ceiling in writing (~500 from 1001-port range, NOT stale 20-call figure) | W4 |
| G8 | Staging definition: staging-setup task with owner OR test-tenant rows in prod DB | W5 prep |
| G10 | Multi-tenant activation (4b flag flip) based on G9 staging evidence | W6 |
| G11 | MariaDB 10.x image sourcing (air-gapped tarball vs private registry vs native — Docker Hub/GCR 403) | W7 |
| G12 | R10 CentOS 7.9 → Rocky/Alma 9 approach + timeline | W8 |
| R11 | `max_contacts=1` vs multi-device | W4 (PBX config) |

---

## 4. Universal per-window gate (every window, all W1–W8)

Before any window opens:
1. `pg_dump` completed + checksum verified.
2. `core show channels == 0` (0 active calls).
3. Rollback build tagged + pre-tested.
4. Alert armed for the window's jobs.
5. PO approval recorded for that window's gate.

No window opens without all five.

---

## 5. Revised ordered workflow (W1–W8)

**Day-1 prep lanes L1–L6 (parallel, read-only/scratch):**

- L1 doc/hygiene: PGPASSWORD sweep, trust-proxy audit
- L2 DB diagnosis: Nov-29 non-execution root cause, pg2mariadb fix, lastok alert design
- L3 infra scratch: MariaDB 10.x scratch test, air-gapped images
- L4 media prep: firewall draft, R12 read-only, `CC_TURN_PUBLIC_IP` template draft
- L5 automation prep: watchdog gate, cron logging
- L6 multi-tenant prep: `|| 1` patch plan, staging decision, GAP-1–GAP-7

**Strictly sequential prod windows:**

| Window | Phase | Content | PO gate |
|---|---|---|---|
| W1 | Phase-0 security | Widget creds removed from public response; single rotation (C1+C2+C3/C4); PGPASSWORD redaction; trust-proxy fix | G0 |
| W2 | Phase-1 DB/RLS | MariaDB sync restoration; lastok alert; `user_groups` RLS decision + `WITH CHECK`; `users` RLS extension; pg2mariadb RLS-skip fix commit | G2 |
| W3 | Phase-3 watchdog/cron | Watchdog gate on 0 active calls; PBX reload gate; `.reload-pending` clear + stuck alert; deferred-cycles alert; structured cron logging + alerting | G4 |
| W4 | Phase-2b TURN/firewall | `CC_TURN_PUBLIC_IP` + coturn external-ip; firewall `50000-51000/udp` LAN; WAN 3478+relay if public; TURN secret verify; R12 sizing | G6, R11 |
| W5 | Phase-4a fail-closed MT (inert flag) | `|| 1` removal behind flag; `POST /api/tenants`; pg2mariadb + RLS extension for tenant schemas; 2-tenant staging validation | G8, G9 evidence |
| W6 | Phase-4b activation | `tenantResolver` flag flip; verify `tenant_id` enforced | G10 (irreversible) |
| W7 | MariaDB 10.x cutover | Scratch-copy validation; image sourcing; dialect pass; prod cutover (own downtime) | G11 |
| W8 | OS migration | CentOS 7.9 → Rocky/Alma 9 | G12 |

**Never combine W6/W7/W8 with each other or with any other window.**

---

## 6. Rollback requirements

Every production change must have:
- Pre-change backup (`pg_dump` + checksum).
- Tagged rollback build, pre-tested.
- Documented rollback steps (DDL DROP, config restore, container restart with old image).
- Rollback tested in staging where applicable.

RLS rollback: `DROP POLICY tenant_isolation` per table; `ALTER ROLE callcenter BYPASSRLS`. App-level `qTenant` remains.

---

## 7. Server-access precondition

All windows W1–W8 require SSH/read-only access to 192.168.250.42. Server unreachable since ~2026-12-01 (17-day gap). Until access restored:
- All work is plan/design/read-only audit only.
- No production window may open.
- All server-dependent claims classified UNKNOWN/DOCUMENTED.

---

## 8. Incident response during a window

- Abort conditions: `/health` failing with active calls; `core show channels > 0` at restart time; sync failure mid-window; any unexpected error.
- On abort: stop, record state, rollback if changes were applied, PO notified before resume.
- Post-change observation period: minimum one full cycle of affected cron + health check before next window.

---

## 9. Documentation of changes

Every executed window must be recorded: gate approval, backup checksum, start/end times, changes applied, verification results, rollback status, observation period. No change considered complete without this record.

---

**Awaiting PO approvals (G0–G12) and restored server access before any production window.**
