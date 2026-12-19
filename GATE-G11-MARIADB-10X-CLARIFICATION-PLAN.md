# GATE G11 — MariaDB 10.x Clarification Plan (YMax)

**Status:** CLARIFICATION REQUIRED (PO decision, pasted_content id=b79a).  
**Mode:** PLAN/READ-ONLY. No MariaDB deploy/replace without PO execution approval + server access.  
**Server:** 192.168.250.42 UNREACHABLE since ~1 Dey 1405 (2026-12-01). Execution BLOCKED until SSH restored.  
**Reference:** [MARIADB-ROLE-AND-RECOVERY-DECISION.md](C:\Users\someBody\Desktop\voip-centos\MARIADB-ROLE-AND-RECOVERY-DECISION.md).

---

## 1. Scope (G11)

- Clarify exactly what is meant by "MariaDB 10.x image/source".
- Document: intended version, official image/source, role in architecture (mirror / reporting / backup target / DR), synchronization mechanism, RPO/RTO, recovery/restore procedure.
- Do NOT deploy or replace any production database component.
- MariaDB 5.5.68 remains logical mirror / backup-only — NOT a standby.

---

## 2. Clarification items (PO to answer before W7 design proceeds)

| Item | Question |
|------|----------|
| Version | Exact MariaDB 10.x minor version target (10.6 / 10.11 / other)? |
| Source | Air-gapped tarball, private registry, or native host install? (Docker Hub / mirror.gcr.io 403 due sanctions — documented constraint.) |
| Role | Mirror, reporting DB, backup target, or DR component? |
| Sync | Logical reload via pg2mariadb.py, or replication/CDC? |
| RPO/RTO | Acceptable data loss and downtime targets? |
| Recovery | Documented restore procedure from MariaDB backup? |

---

## 3. Constraints (stand)
- Do NOT promote MariaDB to primary (protocol #9).
- W7 is a dedicated window — NOT co-scheduled with W6 (multi-tenant) or W8 (OS migration).
- Scratch-copy validation first: row counts + checksums vs 5.5 mirror.
- pg2mariadb 10.x dialect pass required before cutover.
- No server access until SSH restored.

---

## 4. Open unknowns (server-dependent)
| # | Unknown |
|---|---------|
| U-3 | pg2mariadb RLS-skip fix confirmed against `/var/log/pg2mariadb.log` |
| U-9 | Container/DB status after 17-day outage |
| U-16 | `lib/db.js` MariaDB translation layer — unverified, not in production path |

---

**Awaiting: PO clarification answers (G11) + restored SSH access + PO execution approval before W7.** No MariaDB change without all.
