# YMAX-STAGING-ENVIRONMENT-DESIGN.md
# Staging Environment Design (YMax)

**Status:** PROPOSED — awaiting PO decision G8  
**Date:** 2026-12-18  
**Mode:** PLAN/DESIGN/READ-ONLY. No staging build without PO approval + server access.  
**Server:** 192.168.250.42 UNREACHABLE since ~2026-12-01.

---

## 1. Problem

No staging environment exists. Multi-tenant activation (Phase 4) cannot be validated safely against production. Cross-tenant isolation, Socket.IO cross-room behavior, provisioning parity, and fail-closed tenant resolution all untested.

**PO decision G8 required:** staging-setup task with owner OR test-tenant rows in prod DB.

---

## 2. Recommended staging model (minimal viable)

Isolated VM/container on a separate host (or segregated namespace) mirroring production:

| Component | Staging spec |
|---|---|
| OS | CentOS 7.9 (same as prod) or Rocky/Alma 9 (mirror prod target) |
| PG 16 | `callcenter` DB, seeded from prod `pg_dump` (sanitized) |
| MariaDB 5.5.68 | native mirror (same as prod) |
| App container | Node/Express v3.0.1, image built from same source (no bind-mount) |
| Asterisk 20.21 | RTP range 50000-51000, isolated network |
| coturn 4.6.1 | LAN-only (no public IP needed for staging) |
| Firewall | LAN-only rich rules mirroring prod |
| Tenants | Tenant 1 (acme, from prod seed) + Tenant 2 (seed, new) |

**Network isolation:** Staging must NOT route to production PBX/media. Separate VLAN or host.

---

## 3. Staging validation checklist (W5 exit → G9 evidence)

| Test | Expected result |
|---|---|
| Cross-tenant query (tenant 1 reads tenant 2 calls via app) | 0 rows / 404 |
| Cross-tenant INSERT via app | rejected (WITH CHECK on RLS tables) |
| Socket.IO cross-room | tenant 1 client cannot join `tenant:2` room; events not delivered across rooms |
| `POST /api/tenants` provisioning | creates tenant 2 row + auto-provisions SIP + DB |
| `|| 1` fail-closed | missing/invalid tenant → 401/404, never tenant 1 |
| RLS `user_groups` | per G2 decision (tenant_id added or RLS dropped) |
| pg2mariadb parity | row counts + checksum match after tenant-2 creation |
| Widget endpoint | no creds unauthenticated (P0-1 fix verified) |
| Watchdog/PBX gate | no restart/reload during active calls |

---

## 4. Alternative (if PO rejects dedicated staging)

Test-tenant rows in prod DB — **higher risk**, requires:
- 0 active calls window.
- Full pg_dump backup before seeding tenant 2.
- All multi-tenant tests run in prod with rollback ready.
- Residue cleanup after (test users 12/13, ext 1000-1005 overlap, spool blocks, queue support-3).

Not recommended. Dedicated staging preferred.

---

## 5. Open unknowns (server-dependent)

| # | Unknown |
|---|---|
| U-9 | Container/host status after 17-day outage (staging build target) |
| U-11 | Production hardware class (for staging sizing) |
| U-17 | Whether a second host/VM is available for staging |

---

**Awaiting PO decision (G8) and restored server access before any staging build.**
