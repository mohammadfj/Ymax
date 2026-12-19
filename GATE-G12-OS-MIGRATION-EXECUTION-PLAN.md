# GATE G12 — CentOS 7.9 → Rocky/Alma 9 Migration Execution Plan (YMax)

**Status:** APPROVED AS STRATEGIC MIGRATION DIRECTION ONLY (PO decision, pasted_content id=b79a).  
**Mode:** PLAN/READ-ONLY. No production migration without PO execution approval + server access + staging validation first.  
**Server:** 192.168.250.42 UNREACHABLE since ~1 Dey 1405 (2026-12-01). Execution BLOCKED until SSH restored.  
**Reference:** [YMAX-PRODUCTION-CHANGE-CONTROL.md §W8](C:\Users\someBody\Desktop\voip-centos\YMAX-PRODUCTION-CHANGE-CONTROL.md).

---

## 1. Scope (G12)

- Strategic direction: prefer NEW HOST + controlled migration over in-place production OS upgrade.
- Compatibility + migration plans for: Asterisk 20.21, coturn 4.6.1, PostgreSQL 16, Nginx, Node.js application, Docker/runtime, firewall/networking, backup/restore.
- Target OS and final migration approach validated in STAGING first.
- No production migration authorized.

---

## 2. Preconditions (all must hold before W8 window)

1. PO execution approval for G12 production migration.
2. SSH access to 192.168.250.42 restored + verified.
3. Target OS confirmed (Rocky 9 or Alma 9) + validated in staging.
4. Full `pg_dump` + checksum verified (pre-migration backup).
5. `core show channels == 0` (0 active calls) during migration cutover.
6. Rollback build tagged + pre-tested (ability to roll back to CentOS 7.9 host/image).
7. Alert armed for W8 jobs.

No window opens without all seven.

---

## 3. Migration approach (design only)

**Preferred:** New host with Rocky/Alma 9 → migrate services → cutover → decommission old CentOS 7.9 host.
- Not in-place upgrade of production OS.

**Per-component compatibility (verify in staging):**
- Asterisk 20.21 on EL9 (build from source or EL9 package)
- coturn 4.6.1 on EL9
- PostgreSQL 16 on EL9 (PGDG repo or source)
- Nginx on EL9
- Node.js application — Node version compatibility
- Docker runtime on EL9
- firewalld/nftables rules migration
- pg_dump restore + MariaDB mirror re-point

---

## 4. Coordination constraints
- W8 is a dedicated window — NOT combined with W6 (multi-tenant) or W7 (MariaDB 10.x cutover).
- One risk-domain per window (OS migration only).
- No server access until SSH restored.

---

## 5. Open unknowns (server-dependent)
| # | Unknown |
|---|---------|
| U-9 | Container/DB status after 17-day outage |
| U-11 | Production hardware class |
| U-12 | Codec mix |
| U-13 | Asterisk/coturn build artifacts available for EL9? |

---

**Awaiting: restored SSH access + PO execution approval (G12) + staging-validated target OS before W8.** No production migration without all.
