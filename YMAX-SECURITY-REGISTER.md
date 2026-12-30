# YMax Security Status Register (current, reconciled 2026-12-30)

Source of truth: `P0-IMPLEMENTATION-SEQUENCE.md` + git history. **Historical IDs are NOT renamed** — original and current IDs both shown. The 2026-11-28 "all P0 closed" claim is **superseded** by later G2 multi-tenant work, which re-opened the backup path (OP-0).

## 1. P0 register

| Finding ID (current) | Original ID | Description | Status | Evidence | Remaining risk | PO decision |
|---|---|---|---|---|---|---|
| P0-1a | P0-1 | Widget credential separation | **DONE** | `server.js:222` per-tenant HMAC-SHA1 minting `<ts>:t<tid>`; Cache-Control no-store | low | — |
| P0-1b | P0-1 | **Credential rotation** of any TURN_SECRET ever served | **DEFERRED** | no evidence of unauthenticated exposure (row 4) | secret age unbounded; stale-secret reuse if any leak was missed | PO decides: rotate now or keep with incident-trigger |
| P0-2 | P0-2 | Records IDOR | **DONE** | `qTenant(req.user.tenant_id)` + `path.basename`; foreign → 404 (OBSERVED 2026-12-21) | low | — |
| P0-3 | P0-3 | Login brute-force | **DONE** | loginguard 20/5min IP, 6/10min user, 429; trust proxy=loopback | medium if app is ever exposed beyond loopback (currently loopback-only OBSERVED) | re-test at next public-exposure change |
| P0-4 | P0-4 | Socket.IO fail-open / cross-tenant | **STATIC PASS only** | runtime.js:323 `io.use` → `jwt.verify`; server-side-only auto-join; no global `io.emit` | **runtime NOT verified** (no socket.io-client in container, no registry access — 5 untested dimensions) | run live cross-tenant socket test (Staging, network-permitted env) |
| TURN R2/R3/R5 | P0-5? | TURN auth hardening + port split | **DONE** (2026-11-28) | `lt-cred-mech` removed; `use-auth-secret`+`static-auth-secret`; RTP 50000-51000 vs relay 49160-49200 OBSERVED 12-21 | INFERRED collision: prod TURN relay 49160-49200 == prod Asterisk RTP 49160-49200 (host network) — untested under load | G6 Stage B resolves |

## 2. G2 multi-tenant re-opened items (new since 2026-11-28)

| Finding ID | Description | Status | Evidence | Remaining risk | PO decision |
|---|---|---|---|---|---|
| **OP-0** | prod backup broken since 2026-12-19 (FORCE RLS blocks owner dump ⇒ partials) | **BLOCKED — repo impl done, prod fix pending PO** | `pg_dump -U callcenter` rc=1 OBSERVED 12-21 AND 12-30; 4 partials (23,553 B each) 12-21/23/24; last full = 12-19 (57,401 B) | no usable full prod backup for 11 days and counting | approve OP-0 deployment (5-step plan in `OP-0-BACKUP-REMEDIATION-IMPLEMENTATION.md`) |
| **B3** | `quality_samples` owner-exempt RLS gap | **OPEN — migration prepared** | `relrowsecurity=t, relforcerowsecurity=f`, owner=`callcenter` OBSERVED 12-21 | owner role sees cross-tenant quality samples when GUC empty | approve migration 006 |
| **R12** | 33/80 prod/staging capacity figures | **INFERRED** | no live capacity run | unknown | G6 Stage A/B |

## 3. Explicit non-findings (do not re-raise)

- Cross-tenant socket.io self-join: **impossible** — socket.io v4 has no client-side room join (OBSERVED). Only server-side auto-join path exists, and it is tenant-scoped.

## 4. Naming-conflict resolution

Historical docs used "P0-2 credential rotation" in one place (my `PROJECT-AGENT-HANDOFF.md` §5 mislabel). **Authoritative mapping** (per `P0-IMPLEMENTATION-SEQUENCE.md`): rotation = **P0-1b (DEFERRED)**; records IDOR = **P0-2 (DONE)**. This register is the canonical current numbering; do not silently rename historical IDs.

## 5. What "DONE" means here (avoid over-claim)

DONE = fix present in prod + at least one OBSERVED verification. P0-4 is **NOT** marked DONE — static code review only, runtime unverified. A proposed fix or a static grep alone does not close an item (directive §6).
