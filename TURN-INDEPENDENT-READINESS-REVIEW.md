# TURN-INDEPENDENT-READINESS-REVIEW (WS-05)

**Audit date:** 2026-11-29 | **Mode:** read-only | **Live access:** available (coturn process/config, firewall, ss)
**Verdict:** TURN is **LAN-functional but not internet-ready.** R4 (public reachability) deferred. One active coturn instance (PID 22666) on `:3478`; REST auth working; relay range 49160-49200; no `external-ip` → no public NAT mapping. Credential rotation overdue (TURN_SECRET unchanged since 2026-11-27).

---

## 1. Coturn process & listener (OBSERVED live)

| Item | Value |
|---|---|
| Process | `turnserver` PID 22666, single instance |
| Listening | `192.168.250.42:3478` UDP + TCP |
| Listening mode | `network_mode: host` (binds host interface directly) |
| Relay-ip | `192.168.250.42` |
| Relay port range | `min-port=49160`, `max-port=49200` (40 ports) |
| Auth mode | `use-auth-secret` + `static-auth-secret=<REDACTED>` |
| Realm | `192.168.250.42` |
| external-ip | **NOT SET** (comment only; rendering strips it when PUBLIC_IP == LAN_IP) |
| TLS/DTLS | `no-tls`, `no-dtls` |
| fingerprint | set |
| stale-nonce | 600 |
| user-quota / total-quota | 0 / 0 |
| no-cli | set |

**Historical note (DOCUMENTED):** Earlier audit (2026-11-27) found two turnserver PIDs (13363 with conf, 17950 default `turnserver -v` using default relay range 49152-65535 → produced relay port `:62018`). Current live state: single PID 22666 → R5 RESOLVED.

## 2. Authentication & credentials (OBSERVED / DOCUMENTED)

- Auth via `use-auth-secret`: app mints short-lived per-tenant credentials `username="<ts>:t<tid>"`, password = HMAC-SHA1 over `static-auth-secret`. Coturn validates via REST-style `use-auth-secret`.
- No per-tenant user lines; no coturn restart on tenant change.
- **Credential rotation:** `TURN_SECRET`/`TURN_PASS` unchanged since 2026-11-27. Not rotated since P0-1 leak discovery.
- Test: `turnutils_uclient -W <secret>` ALLOCATE PASS (prior session); relay ports in 49160-49200.

## 3. Firewall & network (OBSERVED live)

| Rule | Scope | Port/proto | Source |
|---|---|---|---|
| rich rule | public zone | 3478 tcp+udp | 192.168.250.0/24 |
| rich rule | public zone | 49160-49200 udp | 192.168.250.0/24 |
| rich rule | public zone | 443 tcp | 192.168.250.0/24 |
| rich rule | public zone | 10000-10199 udp | 192.168.250.0/24 |
| rich rule | public zone | 15060 udp | 192.168.250.0/24 |
| rich rule | public zone | 22000-22100 udp | 192.168.250.0/24 |
| services | public zone | dhcpv6-client, ssh | all |
| INPUT policy | — | ACCEPT | — |

- All port rules are **LAN-only** (`192.168.250.0/24` source).
- WAN access to 3478/49160-49200 is NOT explicitly accepted by firewalld rich rules (INPUT default ACCEPT means not blocked at host, but no WAN source rule).
- **NAT / external-ip:** None configured. `external-ip` line stripped when PUBLIC_IP == LAN_IP. **No public IP mapping exists.**

## 4. Browser ICE configuration (DOCUMENTED)

- Widget ICE uses `pubIp=lanIp=192.168.250.42` (LAN address served to browsers).
- Off-LAN clients cannot reach TURN (no public IP, no external-ip, no NAT mapping).

## 5. Test levels & status

| Test level | Status | Evidence |
|---|---|---|
| TURN authentication | PASS (DOCUMENTED) | `turnutils_uclient -W` REST ALLOCATE PASS |
| TURN allocation | PASS (DOCUMENTED) | Relay ports 49160/49161/49166 in range |
| Relay connectivity | UNKNOWN live | Not retested in this audit |
| Browser ICE negotiation | LAN only | `pubIp=lanIp=192.168.250.42` |
| Browser-to-browser media | LAN only | Same as above |
| Bidirectional audio | UNKNOWN live | Not tested |
| Public Internet reachability | **NOT READY** | No external-ip, no NAT, LAN-only firewall |

## 6. Findings

**TURN-01 (OBSERVED, important):** No `external-ip` configured → no public NAT mapping → off-LAN WebRTC clients cannot establish TURN relay. R4 deferred (requires PO public IP + NAT + `CC_TURN_PUBLIC_IP`).

**TURN-02 (OBSERVED, medium):** `TURN_SECRET`/`TURN_PASS` not rotated since 2026-11-27 despite P0-1 credential leak discovery. Treat as potentially compromised; rotation requires PO approval.

**TURN-03 (DOCUMENTED, nit):** `turnserver.conf` comments use `;` (coturn wants `#`) → "Bad configuration format: ;" log spam. Harmless but noisy; fix comment format.

**TURN-04 (OBSERVED, nit):** Relay ports bind lazily on successful allocation — no relay listener visible in `ss -lnup` at idle (expected, not a defect).

**Evidence:** Live `docker exec cat /etc/coturn/turnserver.conf`; `ss -ltnp`; `firewall-cmd --list-all`; prior-session `turnutils_uclient` test; `TURN-PRODUCTION-READINESS-REVIEW.md`; `TURN-RTP-CONFLICT-INVESTIGATION.md`.