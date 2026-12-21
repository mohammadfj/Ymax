# YMAX-SECURITY-MASTER-CHECKLIST
Reconciliation of P0-1..P0-4 with evidence. Date 2026-12-21.
Labels: OBSERVED / DOCUMENTED / INFERRED / UNKNOWN / CONFLICTING.

## 0. Naming correction (CONFLICTING → resolved)
- **Credential rotation is tracked under P0-1**, NOT P0-2.
  OBSERVED `P0-IMPLEMENTATION-SEQUENCE.md` row 4: "P0-1 credential rotation decision — DEFERRED — no evidence cred served to unauthenticated party."
- `PROJECT-AGENT-HANDOFF.md` item "A4 — P0-2 credential rotation" is a mislabel; correct = "P0-1 credential rotation (DEFERRED)".
- P0-2 is the **Records IDOR** vulnerability class, already verified fixed. Rotation is an *operational* task, not a vulnerability; keep it out of P0 numbering.

## P0-1 — Widget credential exposure
| | |
|---|---|
| Original vuln | `GET /api/widget/config` leaked TURN + visitor-SIP creds to unauthenticated widget |
| Fix | per-tenant minting via `HMAC-SHA1(TURN_SECRET, "<ts>:t<tid>")`; `Cache-Control: no-store` on credential endpoint (`server.js:224`) |
| Current status | **FIXED + VERIFIED** (DOCUMENTED P0-SECURITY-FINAL-REPORT 2026-11-26; OBSERVED live: coturn `use-auth-secret` + app mints `<ts>:t<tid>` creds — matches) |
| Evidence | P0-1 docs; live coturn config (OBSERVED 2026-12-21) |
| Remaining risk | `TURN_SECRET` is shared across tenants for HMAC seed — per-tenant isolation depends on the `<ts>:t<tid>` username scope, not a per-tenant secret. INFERRED: a TURN client who knows another tenant's username could mint creds only if they know the shared secret — they don't. Acceptable. Low. |
| Rotation task | **OPEN** (DEFERRED): rotate `CC_JWT`, `TURN_SECRET`, SIP/AMI/SFTP passes. No evidence of compromise ⇒ low urgency. Requires PO approval (prod change). |
| Staging verification | staging env has its own `.env` (OBSERVED) — confirm staging TURN_SECRET ≠ prod (UNKNOWN) |
| Production verification | live coturn + app minting OBSERVED working; widget config endpoint returns 200 unauth (by design, now scoped creds) |
| Acceptance criteria | ✔ no static visitor-SIP/TURN creds in widget payload; ✔ creds scoped to tenant+timestamp; ✔ rotation runbook exists |

## P0-2 — Recording IDOR
| | |
|---|---|
| Original vuln | `GET /api/records/:uniqueid` readable cross-tenant (IDOR) |
| Fix | `qTenant(req.user.tenant_id)` + `path.basename` guard |
| Current status | **FIXED + VERIFIED** (DOCUMENTED P0-SECURITY-FINAL-REPORT; tests: own=200, foreign=404) |
| Evidence | P0-2 docs + final report test matrix |
| Remaining risk | none OBSERVED. Depends on `qTenant`/RLS being sound (see RLS matrix — SELECT isolation verified). |
| Staging verification | not re-run on staging (UNKNOWN) |
| Production verification | 404 on foreign uniqueid OBSERVED in final report |
| Acceptance criteria | ✔ foreign-tenant record ⇒ 404; ✔ export gated to admin/operator (403 observed) |

## P0-3 — Login rate limiting + trusted proxy
| | |
|---|---|
| Original vuln | no login brute-force limit; `trust proxy` spoofable source IP |
| Fix | `lib/loginguard.js`: per-IP 20/5min, per-user 6/10min, 429 lockout; `trust proxy = "loopback"`; IP from `req.ip` |
| Current status | **FIXED + VERIFIED** (DOCUMENTED; 7th failure ⇒ 429 observed) |
| Evidence | P0-3 doc + final report |
| Remaining risk | if a real proxy (not loopback) is ever introduced, `req.ip` source changes — re-verify trust-proxy setting. INFERRED low risk currently (single host, no upstream LB). |
| Production verification | 429 after 6 OBSERVED in final report |
| Acceptance criteria | ✔ lockout fires; ✔ source IP cannot be spoofed via X-Forwarded-For (loopback-only trust) |

## P0-4 — Socket.IO tenant isolation
| | |
|---|---|
| Original vuln | client-controlled `socket.join()` could enter another tenant's rooms; no `io.use` auth |
| Fix | `runtime.js:323` `io.use` → `jwt.verify(handshake.auth.token, CC_JWT)` (fail-closed, no token = refused); **server-side-only** auto-join into own-tenant rooms (`tenant:<tid>`, `admin:t<tid>` admin-only, `operators:t<tid>`, `op:t<tid>:<ext>`); socket.io v4 has NO client-side room join; chat gated by `mayUseChat`+`fullChan`; no global `io.emit`; all emits tenant-scoped |
| Current status | **STATIC PASS** (DOCUMENTED P0-4-SOCKETIO-ISOLATION-REVIEW, corrected 2026-12-20). **Runtime PASS NOT established.** |
| Evidence | static review of `runtime.js` + `server.js` (md5-identical prod/staging). Live probe NOT run (no socket.io-client in container, no npm registry access). |
| Remaining risk / untested dimensions | ① runtime auth actually enforced (JWT rejected on bad/expired) ② cross-tenant room leakage under live sockets ③ reconnection behavior (does a reconnect re-auth? `io({auth:{token}})` re-sends) ④ revoked/expired session ⑤ tenant status/role change mid-session. **All UNKNOWN — no live evidence.** |
| Staging verification | **NOT done.** Design: two browser contexts (tenant 1 admin + tenant 2 admin) via socket.io-client; assert each receives only own-tenant emits; force cross-join attempt; verify denial. Needs a network-reachable socket.io-client (out-of-band host, not the network-isolated container). |
| Production verification | same test against prod 3006, 0 active calls, PO approval. |
| Acceptance criteria | ✔ no socket without valid JWT connects; ✔ a connected socket cannot join a foreign-tenant room; ✔ emits never cross tenant; ✔ reconnect re-authenticates; ✔ revoked JWT rejected. |

## Summary matrix
| P0 | vuln fixed | static | runtime | rotation |
|----|----|----|----|----|
| P0-1 | ✔ OBSERVED | ✔ | ✔ (live coturn minting) | **OPEN/DEFERRED** |
| P0-2 | ✔ DOCUMENTED | ✔ | ✔ (404) | n/a |
| P0-3 | ✔ DOCUMENTED | ✔ | ✔ (429) | n/a |
| P0-4 | ✔ DOCUMENTED | ✔ (PASS) | **NOT verified** | n/a |

**Bottom line:** P0-1/2/3 have runtime evidence. **P0-4 is static-only; a live cross-tenant socket test is still required** to claim a full runtime PASS. Credential rotation (P0-1) is the only open security action and is DEFERRED pending PO decision.

## What user must re-verify
- P0-4 live socket isolation test (currently static-only).
- Whether staging `TURN_SECRET` differs from prod.
- `trust proxy` value if any upstream proxy is later added.
