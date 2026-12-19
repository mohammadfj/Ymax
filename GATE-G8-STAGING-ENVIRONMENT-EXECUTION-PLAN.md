# GATE G8 — Staging Environment Execution Plan (YMax)

**Status:** APPROVED FOR DESIGN (PO decision, pasted_content id=b79a).  
**Mode:** PLAN/READ-ONLY. No staging build, no server write without PO execution approval + restored server access.  
**Server:** 192.168.250.42 UNREACHABLE since ~1 Dey 1405 (2026-12-01).  
**Reference:** [YMAX-STAGING-ENVIRONMENT-DESIGN.md](C:\Users\someBody\Desktop\voip-centos\YMAX-STAGING-ENVIRONMENT-DESIGN.md).

---

## 1. Scope (G8)

- Genuinely independent staging environment — NOT a test-tenant inside production DB (PO explicitly rejected test-tenant as substitute).
- Separate: application environment, database, Asterisk/PBX, SIP resources, recording storage, credentials/secrets.
- Repeatable deployment + test procedures.
- Actual provisioning NOT authorized until access + infrastructure requirements satisfied.

---

## 2. Preconditions (all must hold before staging build)

1. PO execution approval for G8 staging setup (after design sign-off).
2. SSH access to 192.168.250.42 restored + verified (for source seed + reference).
3. Staging host/VM available (separate host or segregated VLAN — MUST NOT route to production PBX/media).
4. pg_dump of production (sanitized) available for seeding.
5. Rollback: staging is disposable — delete VM/namespace if needed.

No staging build without 1–4.

---

## 3. Staging specification (minimal viable)

| Component | Staging spec |
|-----------|-------------|
| OS | CentOS 7.9 (same as prod) or Rocky/Alma 9 (mirror prod target) |
| PG 16 | `callcenter` DB, seeded from prod `pg_dump` (sanitized — secrets redacted) |
| MariaDB 5.5.68 | native mirror (same as prod) |
| App container | Node/Express v3.0.1, image built from same source (no bind-mount) |
| Asterisk 20.21 | RTP range 50000-51000, isolated network |
| coturn 4.6.1 | LAN-only (no public IP needed for staging) |
| Firewall | LAN-only rich rules mirroring prod |
| Tenants | Tenant 1 (acme, from prod seed) + Tenant 2 (seed, new) |

**Network isolation:** Staging must NOT route to production PBX/media. Separate VLAN or host.

---

## 4. Staging validation checklist (W5 exit → G9 evidence)

| Test | Expected result |
|------|-----------------|
| Cross-tenant query (tenant 1 reads tenant 2 calls via app) | 0 rows / 404 |
| Cross-tenant INSERT via app | rejected (WITH CHECK on RLS tables) |
| Socket.IO cross-room | tenant 1 client cannot join `tenant:2` room; no cross-room events |
| `POST /api/tenants` provisioning | creates tenant 2 row + auto-provisions SIP + DB |
| `|| 1` fail-closed | missing/invalid tenant → 401/404, never tenant 1 |
| RLS `user_groups` | per G2 decision |
| pg2mariadb parity | row counts + checksum match after tenant-2 creation |
| Widget endpoint | no creds unauthenticated (P0-1 fix verified) |
| Watchdog/PBX gate | no restart/reload during active calls |

---

## 5. Alternative (if PO rejects dedicated staging) — NOT RECOMMENDED

Test-tenant rows in prod DB — higher risk:
- 0 active calls window.
- Full pg_dump backup before seeding tenant 2.
- All multi-tenant tests run in prod with rollback ready.
- Residue cleanup after (test users 12/13, ext 1000-1005 overlap, spool blocks, queue support-3).

---

## 6. Coordination constraints
- Staging build is design-phase (G8 approved for design only). Provisioning requires separate PO execution approval + restored access.
- Staging does NOT touch production firewall, credentials, or running services.
- No server access until SSH restored.

---

## 7. Open unknowns (server-dependent)
| # | Unknown |
|---|---------|
| U-9 | Container/host status after 17-day outage (staging build target reference) |
| U-11 | Production hardware class (for staging sizing) |
| U-17 | Whether a second host/VM is available for staging |

---

**Awaiting: restored SSH access + PO execution approval (G8 provisioning) before staging build.** Design complete; no implementation without both.
