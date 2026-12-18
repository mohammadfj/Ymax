# ASTERISK-COTURN-PORT-RECONCILIATION.md
# Asterisk RTP & Coturn Port Reconciliation (YMax)

**Status:** PROPOSED — design only  
**Date:** 2026-12-18  
**Mode:** PLAN/DESIGN/READ-ONLY. No firewall, coturn, or Asterisk changes without PO approval + server access.  
**Server:** 192.168.250.42 UNREACHABLE since ~2026-12-01. All live-dependent claims UNKNOWN/DOCUMENTED.

---

## 1. Observed port map (live-verified Nov 29)

| Component | Range | Proto | Source |
|---|---|---|---|
| Production Asterisk RTP | 50000-51000 | UDP | `rtp.conf` rtpstart/rtpend |
| Asterisk RTCP | 50001-51001 (RTP+1) | UDP | INFERRED pairing |
| Asterisk SIP | 5060 | UDP/TCP | container port |
| Coturn TURN/STUN | 3478 | UDP+TCP | `:3478` listener, PID 22666 |
| Coturn relay | 49160-49200 | UDP | `min-port`/`max-port` |
| Lab Asterisk RTP | 22000-22100 | UDP | isolated instance |
| Lab SIP | 15060, 8089 | — | isolated |
| Nginx HTTPS | 443 | TCP | container |
| App | 3006 | TCP | container |

**Port separation RESOLVED (OBSERVED):** Asterisk RTP 50000-51000 vs coturn relay 49160-49200 — no overlap. Earlier dual-coturn-PID conflict (R5) resolved to single PID 22666.

---

## 2. Firewall coverage (OBSERVED gap)

firewalld public zone, INPUT default ACCEPT, rich rules LAN-source `192.168.250.0/24` only:

| Port/proto | Rich rule? | LAN accept | WAN accept | Notes |
|---|---|---|---|---|
| 3478 tcp+udp | YES | 192.168.250.0/24 | No explicit | coturn |
| 49160-49200 udp | YES | 192.168.250.0/24 | No explicit | coturn relay |
| 443 tcp | YES | 192.168.250.0/24 | No explicit | Nginx |
| 10000-10199 udp | YES | 192.168.250.0/24 | No explicit | legacy RTP (stale) |
| 15060 udp | YES | 192.168.250.0/24 | No explicit | lab SIP |
| 22000-22100 udp | YES | 192.168.250.0/24 | No explicit | lab RTP |
| **50000-51000 udp** | **NO** | **NO** | **No** | **production RTP — GAP** |
| ssh, dhcpv6-client | service | all | — | |

**Finding ASTERISK-01 (OBSERVED, medium):** Production RTP range 50000-51000/udp has NO firewalld rich rule. INPUT default ACCEPT means media may work within host/LAN today, but any firewall tightening breaks RTP. Inconsistent with documented port map.

---

## 3. Required firewall changes (W4, PO-gated R4/G6)

1. Add firewalld rich rule: `50000-51000/udp` from `192.168.250.0/24` (production RTP + RTCP).
2. Remove stale `10000-10199/udp` rule if no component still uses it (verify — legacy range).
3. If public TURN intent confirmed (R4): WAN rules for 3478 tcp+udp + 49160-49200 udp from public IP/NAT; `external-ip` + `CC_TURN_PUBLIC_IP`.
4. Confirm RTCP pairing (RTP+1) stays ≤ 51000 — medium confidence inference, verify against live `rtp.conf` + Asterisk 20.21 docs.

---

## 4. Capacity (INFERRED — not groundable from port count alone)

| Metric | Value | Basis |
|---|---|---|
| RTP ports (prod) | 1001 | 50000-51000 inclusive |
| RTP ports per call | 2 | RTP + RTCP (standard) |
| Theoretical headroom | ~500 calls | 1001 / 2 |
| Stale claim | ~20 calls | based on 40-port range (49160-49200) — superseded |

**Cannot estimate realistic concurrent-call capacity from port count.** Requires PO-supplied concurrent-call ceiling (R12), codec bitrate, server CPU/RAM, Asterisk thread limits, TURN relay concurrency. Port-count math is an upper bound only.

**R12:** PO states concurrent-call ceiling in writing (~500 from 1001-port range, NOT the stale 20-call figure). Validate in staging/load test before sign-off.

---

## 5. `max_contacts` (R11 — PO decision)

Operator `max_contacts` = 1 (reduced 2→1 to fix 603-Decline/Forked). Multi-browser/multi-device per operator impact UNKNOWN. PO decision required before any PBX change.

---

## 6. Findings

| ID | Severity | Description |
|---|---|---|
| ASTERISK-01 | Medium | Firewall rule missing for 50000-51000/udp (production RTP LAN) |
| ASTERISK-02 | Nit | Stale ~20-call capacity figure vs actual 1001-port range |
| ASTERISK-03 | Medium | `max_contacts=1` multi-device impact unknown |
| TURN-01 | Important | No `external-ip`/NAT → off-LAN WebRTC unreachable (R4 deferred) |
| TURN-02 | Medium | `TURN_SECRET` not rotated since 2026-11-27 |

---

## 7. Open unknowns (server-dependent)

| # | Unknown |
|---|---|
| U-6 | RTCP pairing confirmation (RTP+1 ≤ 51000) |
| U-8 | Whether any component still uses 10000-10199 |
| U-9 | Container status after 17-day outage (Asterisk/coturn running?) |
| U-10 | `rtp.conf` live content post-outage |

---

**No implementation without PO approval (G0/G4/G6) and restored server access.**
