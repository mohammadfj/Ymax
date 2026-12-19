# GATE G6 — RTP/TURN Capacity & Firewall Execution Plan (YMax)

**Status:** NOT APPROVED — PO rejected ~500 concurrent-call claim; requires proper capacity validation plan first (pasted_content id=b79a).  
**Mode:** PLAN/READ-ONLY. No firewall change, no coturn/Asterisk config change, no public IP/NAT change without PO execution approval + server access.  
**Server:** 192.168.250.42 UNREACHABLE since ~1 Dey 1405 (2026-12-01). Execution BLOCKED until SSH restored.  
**Reference:** [ASTERISK-COTURN-PORT-RECONCILIATION.md](C:\Users\someBody\Desktop\voip-centos\ASTERISK-COTURN-PORT-RECONCILIATION.md), [RTP-CAPACITY-VALIDATION-PLAN.md](C:\Users\someBody\Desktop\voip-centos\RTP-CAPACITY-VALIDATION-PLAN.md).

---

## 1. Scope (G6)

- Add firewalld rich rule: `50000-51000/udp` from `192.168.250.0/24` (production RTP + RTCP LAN).
- Remove stale `10000-10199/udp` rule if unused (verify — legacy range).
- If public TURN intent confirmed (R4): WAN rules for 3478 tcp+udp + 49160-49200 udp; `external-ip` + `CC_TURN_PUBLIC_IP`.
- RTCP pairing confirmation (RTP+1 ≤ 51000).
- Capacity validation plan (staging load test, NOT production).
- `max_contacts` (R11) — DEFERRED by PO, no PBX change.

**PO decision G6 says:** Do NOT change firewall rules or production network configuration. Capacity ~500 NOT accepted as established. Prepare proper RTP/TURN capacity validation plan first.

---

## 2. Preconditions (all must hold before W4 window)

1. PO execution approval for G6 (after R12 capacity ceiling accepted in writing).
2. SSH access to 192.168.250.42 restored + verified.
3. `core show channels == 0` (0 active calls) — firewall change may affect media; do during quiet window.
4. Rollback: previous firewalld rules backed up (`firewall-cmd --runtime-to-permanent` + rule XML backup).
5. Alert armed for W4 jobs.
6. Staging environment available for load test (G8 decision precedes W4 validation).

No window opens without all six.

---

## 3. Execution procedure (W4 window, server-side)

### Step 0 — Read-only audit (before any firewall change)
- `firewall-cmd --list-all` (public zone) — current rich rules.
- `cat /etc/asterisk/rtp.conf` — rtpstart/rtpend (confirm 50000-51000).
- `ss -lnup | grep -E "50000|49160|3478"` — confirm listeners.
- Confirm no component uses 10000-10199 (legacy range).
- Confirm RTCP pairing: Asterisk RTP+1 stays ≤ 51000.

### Step 1 — Firewall changes (production RTP LAN rule)
```bash
# Backup current rules
firewall-cmd --runtime-to-permanent  # or cp /etc/firewalld/zones/public.xml

# Add production RTP rule (LAN only)
firewall-cmd --permanent --zone=public --add-rich-rule='rule family="ipv4" source address="192.168.250.0/24" port port="50000-51000" protocol="udp" accept'

# Remove stale legacy range if unused (verify first in audit)
firewall-cmd --permanent --zone=public --remove-port=10000-10199/udp

firewall-cmd --reload
```

### Step 2 — If public TURN intent confirmed (R4, PO decision)
```bash
firewall-cmd --permanent --zone=public --add-rich-rule='rule family="ipv4" source address="<PUBLIC_IP>" port port="3478" protocol="tcp" accept'
firewall-cmd --permanent --zone=public --add-rich-rule='rule family="ipv4" source address="<PUBLIC_IP>" port port="3478" protocol="udp" accept'
firewall-cmd --permanent --zone=public --add-rich-rule='rule family="ipv4" source address="<PUBLIC_IP>" port port="49160-49200" protocol="udp" accept'
firewall-cmd --reload
# coturn external-ip + CC_TURN_PUBLIC_IP set in coturn config + app env
```

### Step 3 — Verify (W4 exit criteria)
| Check | Expected |
|-------|----------|
| `firewall-cmd --list-rich-rules` | 50000-51000/udp LAN present; 10000-10199 removed (if unused) |
| RTP media test (LAN client → LAN client) | two-way audio, no one-way |
| `ss -lnup` | 50000-51000 UDP listening; 49160-49200 UDP listening (coturn relay) |
| RTCP ports ≤ 51000 | confirmed |

---

## 4. Capacity validation (staging, NOT production)

Phase 1 — Port-theoretic ceiling (read-only):
- 1001 ports / 2 per call = ~500 theoretical max; plan ≤ 400 (20% margin). Labeled INFERRED until load-tested.

Phase 2 — Staging load test (SIPp ramp 50→500):
| Metric | Pass threshold |
|--------|---------------|
| Call setup success | ≥ 99% |
| Media both directions | 100% |
| Asterisk CPU | < 80% sustained |
| Asterisk RAM | < 80% available |
| Call drop rate | < 1% |
| MOS/jitter/loss | MOS ≥ 3.5, jitter < 30ms, loss < 1% |

**Stop condition:** any metric crosses threshold → capacity = last passing step.

### Phase 3 — Production confirmation (read-only, post-W4)
- Verify live `rtp.conf` = 50000-51000.
- Confirm no overlap: coturn relay 49160-49200 vs RTP 50000-51000.
- Confirm firewall rule 50000-51000/udp LAN exists.

---

## 5. Rollback
- Restore previous firewalld rules from backup + `firewall-cmd --reload`.
- If coturn config changed: restore previous coturn config + reload coturn.

---

## 6. Coordination constraints
- Not combined with W6/W7/W8.
- R12: PO states concurrent-call ceiling in writing (~500 from 1001-port range, NOT stale 20-call). Validate before sign-off.
- R11 `max_contacts` DEFERRED — no SIP `max_contacts` change.
- No server access until SSH restored.

---

## 7. Open unknowns (server-dependent)
| # | Unknown |
|---|---------|
| U-6 | RTCP pairing confirmation (RTP+1 ≤ 51000) |
| U-8 | Whether any component still uses 10000-10199 |
| U-9 | Container status after 17-day outage |
| U-10 | `rtp.conf` live content post-outage |
| U-11 | Actual hardware CPU/RAM |
| U-12 | Codec mix in production |

---

**Awaiting: restored SSH access + PO execution approval (G6) + R12 capacity ceiling in writing before W4.** No firewall/coturn change without all.
