# G6-RTP-TURN-CAPACITY-VALIDATION
Verification date 2026-12-21. No firewall or network changes made.

## 1. Port reconciliation (OBSERVED 2026-12-21)

| item | prod | staging | source |
|---|---|---|---|
| Asterisk RTP range | **49160-49200** (41 ports) | 50000-50999 (1000 ports) | `rtp.conf` inside pbx containers |
| coturn relay range | **49160-49200** | 49300-49399 | live `/etc/coturn/turnserver.conf` in turn containers |
| coturn listening | 3478 | 3479 | same |
| coturn auth | static-auth-secret + use-auth-secret (app mints `<ts>:t<tid>` HMAC creds) | same pattern, TURN_USER=ccstg | same |
| coturn limits | user-quota=0, total-quota=0 (unlimited) | same | same |
| Docker network mode | `host` for app/pbx/turn/nginx | `host` for app/pbx/turn | compose.yaml |

### Collision finding (INFERRED, untested — needs PO attention)
Under `network_mode: host`, prod **Asterisk RTP and prod coturn relay both bind the same host UDP range 49160-49200**. Both use the same 41 ports for different flows. INFERRED consequence: a TURN-relayed WebRTC stream and a native Asterisk media stream can be assigned the same host port at different times; concurrent allocation overlap is possible and untested. The G6 audit doc's "33 prod concurrent calls" inference assumed exclusive 41-port RTP pool; TURN sharing the same pool halves or nullifies that headroom in mixed-load scenarios.

**Action (no change made):** G6 phase-2 tests must measure combined RTP+TURN port pressure, not just one. Alternatively stagger prod TURN relay range (e.g. 49201-49300) — a config change requiring PO approval + 0 active calls.

## 2. Media-flow topology (OBSERVED + DOCUMENTED)
- All containers on host network ⇒ no NAT/Docker-bridge port mapping; firewall rules apply to host ranges directly (firewall-cmd/iptables read-only check: no explicit RTP rule lines matched 49xxx/50xxx at observation time; full `--list-all` not captured — UNKNOWN, re-verify).
- `strictrtp=yes` both environments; `icesupport=yes` both.
- coturn `no-tls no-dtls` ⇒ **TCP/3478 + UDP/3478 only; no TLS media or TLS TURN**. WebRTC clients get ICE over UDP/TCP; TURN relay is UDP-only (no-tls ⇒ no TLS over 3478; plain-TCP fallback not configured).
- `stale-nonce=600`, fingerprint on.
- Recording: app-side spool (`/monitor`, SFTP `ccrec`@2222) — recordings flow via AMI/file, NOT via RTP ports ⇒ recording load doesn't consume the 41-port pool, but transcoding/CPU does.

## 3. Capacity estimates — status: INFERRED ONLY
- ~33 prod concurrent media calls (41 ports ⇒ ~40 streams, minus headroom) — **from G6 phase-1 read-only audit, NOT validated by load test.**
- ~80 staging (1000-port pool) — likewise INFERRED.
- Both numbers assume exclusive RTP pool. Given the TURN/Asterisk overlap (§1), **do not use these as acceptance criteria until measured.**

## 4. Test design — two SEPARATE stages (required, per PO instruction: SIPp alone ≠ WebRTC/TURN proof)

### Stage A — SIP signaling/load validation
- Tool: **SIPp** (OBSERVED: `ymax-sip-lab-asterisk` container already exists for lab use; SIPp binary location UNKNOWN — verify on host).
- Scenario: N sequential + N concurrent INVITEs against prod PBX (5060) with realistic hold/answer times; measure: setup rate, 200/180 latency p95, zero-failure threshold, Asterisk CPU/RAM.
- Acceptance gate (proposed): 30 concurrent registered users, 10 concurrent active calls sustained 30 min, setup p95 < 500 ms, 0 channel errors, no port pool exhaustion in `ss -ulpn`.
- Runs on **staging** only for the capacity sweep; prod used for baseline 10-call smoke only. No firewall change needed (SIP already open).

### Stage B — WebRTC media validation (separate, cannot be collapsed into Stage A)
- Load generator: scripted **browser WebRTC** (headless Chromium via Playwright — the repo already uses Playwright MCP patterns; `mvp-test.html` exists as a manual harness) or a real WebRTC SIP client (e.g. JsSIP in headless browser).
- Coverage: ICE candidates incl. TURN relay (force TURN via `--turn-only` flag or host unreachable), bidirectional audio (RTP in both directions, verify via `getStats()` bytesReceived>0 both legs), TURN allocation count from coturn logs (`log-file=stdout` → docker logs), resource consumption (asterisk/coturn CPU+RSS at load), combined RTP+TURN port pressure (§1 collision check).
- Acceptance gate (proposed): 10 concurrent WebRTC sessions all completing 5-min bidirectional audio with ≥99% RTP packet delivery, TURN relay actually used (allocation log lines), combined media+TURN CPU < 60% of 1 core at steady state.
- **Do NOT claim Stage A proves Stage B.** Report both separately.

## 5. Firewall (no changes, per rule)
- Read-only check only. No ports opened, no NAT touched.
- Full current `firewall-cmd --list-all` not captured this audit (iptables grep empty, firewalld output empty — likely iptables-based, not firewalld). **UNKNOWN: which firewall backend gates 3478/3479/49160-49200.** Re-verify before Stage B.

## 6. What user must re-verify
- §1 port-overlap conclusion (inferred — test with combined load).
- §5 firewall backend and which rules cover RTP/TURN ranges.
- SIPp availability/version on host.
