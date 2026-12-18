# RTP-CAPACITY-VALIDATION-PLAN.md
# RTP Concurrent-Call Capacity Validation Plan (YMax)

**Status:** PROPOSED — design only  
**Date:** 2026-12-18  
**Mode:** PLAN/READ-ONLY. No load testing, no server changes without PO approval + server access.

---

## 1. Problem

Handoff/risk register cite ~20 concurrent calls (40-port range) — **stale**. Actual production RTP range is 50000-51000 (1001 ports). Port count alone cannot estimate realistic capacity. R12 requires PO-supplied concurrent-call ceiling in writing before sign-off.

---

## 2. Validation approach (staging, NOT production)

Run in a staging environment mirroring production (Asterisk 20.21, coturn 4.6.1, same RTP range 50000-51000, same host-class hardware). Do NOT run against production.

### Phase 1 — Port-theoretic ceiling (read-only, no server)
- RTP ports: 1001 (50000-51000 inclusive)
- Ports per call: 2 (RTP + RTCP)
- Theoretical max concurrent calls: floor(1001/2) = 500
- Headroom margin: plan for ≤ 400 (20% margin)

**Output:** ceiling number, labeled INFERRED until load-tested.

### Phase 2 — Staging load test (requires server access + PO approval)
Incremental concurrent call ramp (e.g. 50, 100, 200, 300, 400, 500) using SIPp or equivalent. Measure per step:

| Metric | Tool | Pass threshold |
|---|---|---|
| Call setup success rate | SIPp | ≥ 99% |
| Media one-way/two-way RTP | RTCP stats / packet capture | 100% audio both directions |
| Asterisk CPU | `top`/`ps` on host | < 80% sustained |
| Asterisk RSS | `ps` | < 80% of available RAM |
| Asterisk threads | `core show threads` | within Asterisk limits |
| RTP port exhaustion | `ss -lnup | grep 50000-51000` | no port depletion below target |
| Call drop rate | SIPp / Asterisk logs | < 1% |
| MOS/jitter/loss | RTCP XR or probe | MOS ≥ 3.5, jitter < 30ms, loss < 1% |
| coturn relay usage (if TURN path) | coturn stats | relay ports within 49160-49200 |

**Stop condition:** any metric crosses threshold → capacity = last passing step.

### Phase 3 — Production confirmation (read-only, requires server)
- Verify live `rtp.conf` rtpstart/rtpend = 50000-51000.
- Confirm no other component uses 50000-51000 (coturn relay is 49160-49200 — no overlap).
- Confirm firewall rule for 50000-51000/udp LAN exists (post-W4).

---

## 3. Deliverables

1. Documented concurrent-call ceiling (number + basis: theoretical + load-tested).
2. R12 recommendation to PO (ceiling in writing).
3. Firewall rule confirmation (50000-51000/udp LAN).
4. Port-exhaustion monitoring recommendation (alert when free RTP ports < 20%).

---

## 4. Open unknowns

| # | Unknown |
|---|---|
| U-6 | RTCP pairing (RTP+1 ≤ 51000) vs live `rtp.conf` |
| U-9 | Container status after 17-day outage |
| U-11 | Actual hardware CPU/RAM of 192.168.250.42 |
| U-12 | Codec mix in production (G.711 vs Opus vs GSM) |

---

**Awaiting PO approval (R12) and restored server access before any load test.**
