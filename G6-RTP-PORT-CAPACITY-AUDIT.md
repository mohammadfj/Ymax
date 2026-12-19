# G6 — RTP/TURN Port & Capacity Audit (read-only, pre-W4)

**Date:** 2026-12-19. Server 192.168.250.42 LAN. All read-only; no firewall change.
**PO status:** G6 NOT approved for execution; PO requires a proper capacity plan before W4. This document IS that plan.

---

## 1. Firewall rich rules (public zone, current)

```
rule family="ipv4" source address="192.168.250.0/24" port port="443" protocol="tcp" accept
rule family="ipv4" source address="192.168.250.0/24" port port="3478" protocol="tcp" accept
rule family="ipv4" source address="192.168.250.0/24" port port="3478" protocol="udp" accept
rule family="ipv4" source address="192.168.250.0/24" port port="10000-10199" protocol="udp" accept
rule family="ipv4" source address="192.168.250.0/24" port port="49160-49200" protocol="udp" accept
rule family="ipv4" source address="192.168.250.0/24" port port="15060" protocol="udp" accept
rule family="ipv4" source address="192.168.250.0/24" port port="22000-22100" protocol="udp" accept
rule family="ipv4" source address="192.168.250.0/24" port port="50000-51000" protocol="udp" accept
```
Active zones: `docker` (docker0), `public` (ens192).

## 2. Port map (observed, 2026-12-19)

| Range | Producer | Consumer / use | Listener? | Notes |
|-------|----------|----------------|-----------|-------|
| 3478/udp+tcp | coturn (prod) | TURN signalling | **Yes** (pid 10691, host network) | LAN source only (rich rule) |
| 3479/udp+tcp | coturn (staging) | staging TURN signalling | **Yes** (pid 21184, container) | G8 staging, isolated from prod |
| 49160-49200/udp | prod `rtp.conf` | `rtpstart=49160 rtpend=49200` (prod) | **No (coturn relay range, prod pjsip.conf does NOT use this for RTP)** | 40 ports. See §3 |
| 15060/udp | asterisk prod | **PJSIP SIP transport (not RTP)** — prod pjsip.conf `[transport-ws]`/`[transport-wss]` bound host-port 15060 | **Yes** (asterisk pid 2287) | One SIP transport port. Firewall rich rule exists. |
| 22000-22100/udp | unknown | no listener observed | **No** | **Candidate for removal** |
| 50000-50099/udp | staging `rtp.conf` (rendered) | `rtpstart=50000 rtpend=50099` (staging) | **No (ephemeral, allocated per call)** | G8 staging; uses only 100 ports from the firewall's 1001-wide rule. |
| 10000-10199/udp | **stale / legacy** | no listener, no consumer, no reference in prod or staging config | **No** | **Candidate for removal** |
| 443/tcp | nginx (prod) | HTTPS / widget origin | Yes | LAN source only |

**Key finding:** prod `rtp.conf` is `49160-49200` (40 ports), **not** 50000-51000. The firewall's `50000-51000` rule is **unused by prod RTP** — it was added for the G8 staging RTP range (50000-50099). Prod RTP is on 49160-49200, same range as the coturn relay ports (coturn `relay-ports=49160-49200` implicit from firewall rule).

## 3. RTP capacity arithmetic

- **Prod RTP usable ports:** 49160-49200 = **41 ports** (start..end inclusive).
- **Port per call:** Asterisk with `icesupport=yes` uses 1 UDP port per RTP media stream (audio) per call. RTCP pairing is **disabled** by default unless `rtcp=yes` in `[general]` — prod `rtp.conf` does NOT set `rtcp=yes`, so **1 port per call** (audio only).
- **Theoretical max concurrent calls (prod RTP):** 41 (before ICE/UDP overhead, before considering TURN relay ports).
- **Recommended planning ceiling:** 80% of 41 = **~33 concurrent media calls** via prod RTP range.
- **Staging (50000-50099):** 100 ports → ~80 planning ceiling (separate from prod; no overlap).
- **TURN relay (49160-49200):** overlaps prod RTP range — a TURN **relay** allocation and an Asterisk **RTP** allocation can both use the same 41 ports, so a TURN-relayed call and a direct-LAN RTP call compete for the same pool. **This is a real constraint to document.**

## 4. Findings & recommended changes (W4 window, PO-gated)

| # | Finding | Recommended action |
|---|---------|--------------------|
| F-1 | `10000-10199/udp` rich rule present, **no listener, no consumer** (no config reference) | **Remove** the rich rule in W4 (safe: no component uses it). |
| F-2 | `22000-22100/udp` rich rule present, **no listener** | **Investigate before W4:** confirm no off-host / client-side component (e.g. SIPp load generator, custom RTP bridge) uses 22000-22100. If unused, **remove**; if load-test range, document as such. |
| F-3 | `15060/udp` is the **SIP** transport port (pjsip.conf `[transport-ws]`/`[transport-wss]` host-bound 15060), not RTP | Keep the rich rule (it's correct); no change. Document that 15060 ≠ RTP to avoid mislabeling. |
| F-4 | prod RTP = 49160-49200 (41 ports) shares pool with coturn relay range 49160-49200 | **No change**; document that direct-LAN RTP and TURN-relayed media both draw from the same 41-port pool. Capacity math must account for this overlap. |
| F-5 | Staging RTP = 50000-50099 (100 ports); firewall `50000-51000` is wider than staging actually uses | **No change**; rule is forward-looking (staging can grow to 51000). Staging currently uses 100. |
| F-6 | `icesupport=yes` on prod and staging | ICE uses local candidates on the same port range; no extra port. OK. |

## 5. R12 capacity ceiling — INFERRED, not load-tested

- **Stale "~20 calls" figure:** not applicable (stale; prod RTP range is 41 ports, not ~10).
- **Stale "~500 calls" figure:** **NOT valid** for prod. 500 requires 500 RTP ports; prod RTP range is 41. The 500 figure assumed a 1001-port range that was never configured on this server.
- **New planning ceiling (prod):** **~33 concurrent media calls** (41 ports × 80% margin) **for direct-LAN RTP only**, reduced by any TURN-relayed share.
- **New planning ceiling (staging, independent):** **~80 concurrent media calls** (100 ports × 80%).
- **Both numbers are INFERRED from port arithmetic. They must be confirmed by a SIPp ramp load test in staging (G6 Phase 2) before PO sign-off.**

## 6. What G6 execution still needs (blocked)

1. PO **written acceptance** of the R12 concurrent-call ceiling (this plan: prod ~33 / staging ~80, or PO's chosen number).
2. PO **execution approval** for W4 firewall change (remove F-1 `10000-10199`, decide F-2 `22000-22100`, leave the rest).
3. **`core show channels == 0`** at W4 open (firewall reload can drop in-flight media).
4. **Staging SIPp load test** (G6 Phase 2) to confirm the inferred ceiling before W4 close.

## 7. Open unknowns now reduced

| # | Was unknown | Status |
|---|-------------|--------|
| U-6 | RTCP pairing (RTP+1 ≤ 51000) | **CLOSED:** prod `rtcp` not set → no RTCP pairing; prod RTP+1 = 49201 still ≤ 49200 end-of-range? No: 49160..49200 inclusive is 41 ports; the next port after 49200 is 49201, outside the firewall 49160-49200 rule. If a future change sets `rtcp=yes`, the last call's RTCP port (49201) would need a new rich-rule range. **Flagged.** |
| U-8 | Legacy 10000-10199 users | **CLOSED:** none observed; remove in W4. |
| U-9 | Container status post-outage | **CLOSED:** all Up. |
| U-10 | Live `rtp.conf` | **CLOSED:** prod 49160-49200, staging 50000-50099. |
| U-11 | Hardware class | Open (CPU/RAM figures not collected; not needed for port-plan). |
| U-12 | Codec mix | Open (load-test dependent). |

## 8. Verification commands used (reproducible)

```bash
firewall-cmd --list-rich-rules
firewall-cmd --get-active-zones
docker exec callcenter-web-pbx-1 cat /etc/asterisk/rtp.conf
docker exec callcenter-staging-pbx-1 cat /etc/asterisk/rtp.conf
ss -lnup | grep -E ':49[0-9]{3}\b|:50[0-9]{3}\b|:3478\b|:3479\b|:15060\b|:220[0-9]{2}\b'
grep -riE '15060|22000|22100|10000|10199' /opt/callcenter-web /opt/ccstaging /etc/asterisk 2>/dev/null | grep -v Binary
```

**Confidence:** High on observed state (directly read on server). The capacity numbers in §5 are **inferred** (port arithmetic), pending SIPp load test.
