# YMAX-CANONICAL-ROADMAP-UPDATED (2026-12-21)
Supersedes `CANONICAL-YMAX-ROADMAP.md` (2026-11-28) for status tracking. Historical doc preserved, not rewritten.
States separated: **Doc** (design/plan written) / **Staging** (executed on staging) / **Prod** (executed on production).

## 0. New top-level blocker (2026-12-21, this audit)
- **OP-0 (BLOCKING): prod nightly backup broken** — `pg_dump -U callcenter` fails under FORCE RLS (PG16 owner-not-exempt-when-forced). Last full dump 2026-12-19. Silent (cron swallows stderr). Partials (23KB) SURVIVE the prune (>10k threshold) ⇒ they masquerade as current backups — worse than first reported (corrected 2026-12-22). Re-verified 2026-12-22: still rc=1, no Dec 22 dump (host rebooted 08:06). **Re-verified 2026-12-30: rc=1 persists, 4 identical 23,553 B partials (12-21/23/24), host was down 12-25..29.** Repository-level fix now implemented + tested: `tools/backup/cc_pg_backup.sh` (26/26 sandbox tests) + `OP-0-BACKUP-REMEDIATION-IMPLEMENTATION.md` + `OP-0-BACKUP-VALIDATION-REPORT.md`. **Staging validation + production deployment still pending PO approval.** See `POSTGRESQL-RLS-FINAL-VERIFICATION.md` §5-6.

## 1. Workstream status (corrected)

| WS | scope | Doc | Staging | Prod | blocker |
|---|---|---|---|---|---|
| WS-0 | baseline audit | ✔ | — | — | — |
| WS-1 | V1 hardening (JWT, RTP, rebrand, compose) | ✔ | — | ✔ complete | — |
| WS-1b | QC + SQL translation + PBX fixes | ✔ | — | ✔ complete | — |
| WS-2 | P0 security remediation | ✔ | — | ✔ P0-1/2/3 verified | **P0-4 runtime test still open** |
| WS-2B | Multi-tenant activation | doc exists (MULTI-TENANT-*) | tenant 2 lives on staging only | **NOT ACTIVE** | R6 (`|| 1` fail-open), ADR-001, **OP-0**, P0-4 runtime |
| WS-3 | DB decision (PG kept) | ✔ | — | ✔ | — |
| WS-4 | TURN reliability | ✔ | partial | public reachability deferred to PO | — |
| **WS-5 (new)** | G2 RLS hardening | GATE-G2 ✔ | — | ✔ EXECUTED 2026-12-19 | quality_samples gap; cross-tenant write test |
| **WS-6 (new)** | G8 staging parity + recovery | GATE-G8 ✔, record ✔ | ✔ built + tenant 2 | — | reboot test; no staging watchdog |
| **WS-7 (new)** | G6 capacity validation | GATE-G6 + this audit's `G6-RTP-TURN-CAPACITY-VALIDATION.md` | test env ready | not approved | **PO approval + SIPp stage A/B** |
| WS-8 | G12 OS migration (Rocky/Alma 9) | GATE-G12 doc only | — | — | no migration authorized; drill only |

## 2. Gate status reconciliation (conflicts resolved)
- **G0** design-only approved. **G2** EXECUTED (prod, 2026-12-19) — matches live RLS matrix.
- **G4** watchdog EXECUTED; alert-sink U-21 open (no external alert channel).
- **G6** NOT APPROVED for prod change. Phase-2 = this roadmap's WS-7 (SIPp on staging first). New finding §G6 doc §1: prod TURN + Asterisk share 49160-49200 (INFERRED collision) — must be resolved in the capacity test, not by ad-hoc config.
- **G8** design APPROVED + staging BUILT. Open: reboot-recovery test (contained version, STAGING-READINESS-AND-RECOVERY §3), staging watchdog gap.
- **G11** MariaDB 10.x clarification — doc task, open.
- **G12** OS migration — strategic direction approved, **execution NOT authorized** (per this audit's rules).
- **R11** max-contacts — DEFERRED.
- Handoff naming error: "P0-2 credential rotation" → **P0-1 credential rotation (DEFERRED)** (YMAX-SECURITY-MASTER-CHECKLIST §0).

## 3. Dependency order (corrected)
```
OP-0 (backup fix) ──► restore-verification runbook
P0-4 runtime test (staging, then prod) ──► WS-2B exit gate (with R6 + ADR-001)
WS-7 stage A (SIPp, staging) ──► WS-7 stage B (WebRTC/TURN, staging) ──► G6 W4 firewall decision (prod, 0 active calls, PO approval)
staging reboot test ──► G8 readiness sign-off
R6 fail-open removal + ADR-001 finalization ──► multi-tenant activation decision (DO NOT ACTIVATE until OP-0 closed: a broken backup under multi-tenant data = unrecoverable loss)
```

## 4. What can proceed WITHOUT SSH / without PO execution approval
- All documentation/analysis (this batch).
- Reading prod state (read-only SSH audit — allowed).
- Designing Stage-A/B test harness (scripts into repo; running them = execution, needs approval).
- G11 clarification doc.

## 5. What requires PO execution approval
- OP-0 backup cron fix + any manual `pg_dump -U postgres` snapshot.
- P0-1 credential rotation.
- G6 Stage A/B execution (SIPp + WebRTC load on staging).
- G6 W4 firewall change (only after written R12 capacity result, 0 active calls).
- Staging reboot/recovery drill + unit `After=` fix.
- `ALTER TABLE quality_samples FORCE ROW LEVEL SECURITY` (if PO wants the gap closed).
- Multi-tenant activation (explicitly NOT authorized now).
- OS migration (explicitly NOT authorized).
- `infallible_archimedes` cleanup (deferred; origin confirmed = old compose app container, no mounts/links — deletion is destructive ⇒ PO call).

## 6. Recommended single next workstream (decision, justified)
**OP-0: restore the production backup.** Reasoning: it is the only blocker that is actively worsening (one more silent failure = no full dump at all, not just stale), it gates multi-tenant activation (can't run two tenants' data on a broken backup), and the fix is small + reversible (cron line change + rc logging, rollback = old cron line). R6/ADR-001 and G6 are larger and non-degrading. No prod work begins without PO approval of the change plan.

## 7. Stale/obsolete document list (keep for history, do not trust)
`AGENT-READABLE-STATUS.md` (2026-11-23), `HANDOFF-FULL-STATUS-2026-11-22.md`, `HANDOFF-REPORT-2026-11-29.md`, `INDEPENDENT-HANDOFF-AUDIT.md` (pre-G2), `YMAX-CANONICAL-CURRENT-STATE.md`, `YMAX-RECOMMENDED-IMPLEMENTATION-ROADMAP.md`, `to-ZCode-handoff.md`, `ZCODE-*`. RLS/backup claims inside these predate G2 and are superseded by this batch.
