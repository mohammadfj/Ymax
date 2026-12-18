# ASTERISK-RTP-INDEPENDENT-REVIEW (WS-06)

**Audit date:** 2026-11-29 | **Mode:** read-only | **Live access:** available (rtp.conf, ss, docker)
**Verdict:** Two Asterisk instances exist but only **one is production** (`callcenter-web-pbx-1`, RTP 50000-51000). The lab instance (`ymax-sip-lab-asterisk`, RTP 22000-22100) is isolated. Firewall does **not** accept `50000-51000/udp` from LAN — potential media connectivity gap. `max_contacts=1` documented but impact unknown. RTP capacity cannot be estimated from port count alone.

---

## 1. Asterisk instances (OBSERVED live)

| Container | Role | Network mode | RTP range | RTCP | SIP port |
|---|---|---|---|---|---|
| `callcenter-web-pbx-1` | Production PBX | host | 50000-51000 | unknown | 5060 |
| `ymax-sip-lab-asterisk` | SIP Lab (isolated) | host | 22000-22100 | unknown | 15060, 8089 |

- Production RTP: `rtpstart=50000`, `rtpend=51000` (1001 UDP ports → ~500 concurrent calls headroom, INFERRED).
- Lab RTP: `rtpstart=22000`, `rtpend=22100` (101 ports → ~50 calls, INFERRED).
- Lab is separate from production (no cross-media).
- Asterisk version: 20.21.0 (both).

## 2. Port separation vs. coturn (OBSERVED)

| Component | Range | Overlap? |
|---|---|---|
| Asterisk RTP (prod) | 50000-51000 | No overlap with coturn |
| coturn relay | 49160-49200 | No overlap with prod RTP |
| coturn relay (historical default instance) | 49152-65535 | **Overlapped both** (resolved — single PID now) |

Port separation (R3) RESOLVED: Asterisk moved from 49160-49200 → 50000-51000; coturn keeps 49160-49200.

## 3. Firewall coverage (OBSERVED gap)

| Port range | Rule source | LAN accept? | WAN accept? |
|---|---|---|---|
| 3478 tcp+udp | rich rule | 192.168.250.0/24 only | no explicit |
| 49160-49200 udp | rich rule | 192.168.250.0/24 only | no explicit |
| **50000-51000 udp** | **NO RULE** | **NO — likely blocked for LAN** | no |

**Finding:** Production RTP range 50000-51000 is not in any firewalld rich rule. LAN clients cannot send/receive RTP media to Asterisk unless INPUT policy ACCEPT allows it (it does, default ACCEPT). So media may work within the host/LAN but is not explicitly permitted by firewall rules. If firewall policy is tightened, RTP will break.

## 4. `max_contacts` (DOCUMENTED)

- Operator `max_contacts` 2 → 1 (bug 603-Decline fix).
- Impact on multi-device/multi-browser per operator: UNKNOWN.
- PO confirmation needed (R11).

## 5. PBX reload watcher (DOCUMENTED)

- Crontab `*/1 * * * *` triggers `pbx_reload.sh` when `/opt/callcenter-web/pbx-spool-gen/.reload-pending` exists.
- Reloads may interrupt media; should be gated on 0 active calls.
- Active calls observed at 0 (prior session); not re-verified live this session.

## 6. Capacity assessment (INFERRED)

| Metric | Value | Basis |
|---|---|---|
| RTP ports (prod) | 1001 | 50000-51000 inclusive |
| RTP ports per call | 2 (RTP + RTCP) | standard |
| Theoretical concurrent calls | ~500 | 1001 / 2 (INFERRED) |
| Previous claim | ~20 calls | based on 40-port range (49160-49200) — **stale** |

**Cannot estimate realistic concurrent-call capacity from port count alone.** Requires: expected concurrent calls (PO), codec bitrate, server CPU/RAM, Asterisk thread limits, TURN relay concurrency.

## 7. Findings

**ASTERISK-01 (OBSERVED, medium):** Firewall rich rules accept `49160-49200/udp` (coturn relay) from LAN but **not `50000-51000/udp`** (production Asterisk RTP). Add firewall rule if policy tightened.

**ASTERISK-02 (INFERRED, nit):** RTP capacity figure (~20 calls, 40 ports) in handoff/risk register is stale relative to actual 1001-port range. Update before PO signs R12.

**ASTERISK-03 (DOCUMENTED, unknown):** `max_contacts=1` multi-device impact unknown (R11 — PO decision).

**ASTERISK-04 (DOCUMENTED, unknown):** PBX reload watcher not gated on active-call state (WS-07 overlap).

**Evidence:** Live `docker exec callcenter-web-pbx-1 grep rtpstart/rtpend`; `ss -ltnp`; `firewall-cmd --list-all`; `RTP-TURN-CAPACITY-REVIEW.md`; `TURN-RTP-CONFLICT-INVESTIGATION.md`; `PRODUCTION-RISK-REGISTER.md` R11/R12.