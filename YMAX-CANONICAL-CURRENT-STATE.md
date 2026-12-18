# YMAX-CANONICAL-CURRENT-STATE

**Canonical date:** 2026-11-29 | **Source:** Independent audit (read-only) | **Server:** 192.168.250.42 (root via Tailscale)

---

## Infrastructure

| Item | Value |
|---|---|
| OS | CentOS 7.9 (EOL 2024-06-30) |
| Host IP | 192.168.250.42 / mahan.opss.ir / Tailscale 100.112.160.17 |
| SSH | LAN port 22 blocked; Tailscale OK |
| Firewall | public zone; INPUT ACCEPT; rich rules accept LAN-only: 3478 tcp+udp, 49160-49200 udp, 443 tcp, 10000-10199 udp, 15060 udp, 22000-22100 udp |
| Monitoring / alerting | None |

## Databases

| DB | Host:Port | Driver | RLS | Role |
|---|---|---|---|---|
| PG 16 (primary) | 127.0.0.1:5432 | `CC_DB_DRIVER=pg` | ON (8 tables) | Live app data |
| MariaDB 5.5.68 (mirror) | 127.0.0.1:3306 (native) | unused by app | N/A | Backup-only logical mirror |

- PG: `callcenter` DB, 16 tables, `callcenter` role `NOBYPASSRLS`, `postgres` superuser bypasses RLS.
- MariaDB: `callcenter` DB, 15 tables (utf8mb4), row counts match PG snapshot; `lastok` = 2026-11-28 18:44 (~26h stale at audit).

## Containers (Docker, all healthy)

| Container | Role | Ports |
|---|---|---|
| callcenter-web-app-1 | Node app (v3.0.1) | 3006 |
| callcenter-web-pbx-1 | Asterisk 20.21 PBX | 5060, RTP 50000-51000 |
| callcenter-web-turn-1 | coturn 4.6.1 | 3478 |
| callcenter-web-nginx-1 | Nginx | 80, 443 |
| ymax-sip-lab-asterisk | Asterisk 20.21 lab (isolated) | 15060, 8089, RTP 22000-22100 |

- No `callcenter-web-db-1` MariaDB container (deleted; native MariaDB used instead).

## Application

- Endpoint `GET /api/widget/config`: **HTTP 200, no auth, returns visitor SIP password + TURN credentials in plain text** (P0-1 NOT remediated — credential isolation missing).
- Endpoint health: `GET /health` → `{"status":"ok","db":"ok"}` (HTTP 200).
- Socket.IO rooms tenant-scoped (`tenant:<tid>`, `adminRoom(tid)`, `opsRoom(tid)`, `opChan(tid,ext)`); ~15 `|| 1` fail-open fallback sites latent.
- `tenantResolver` exists, **not active**; single-tenant fallback `id=1` everywhere.

## TURN / WebRTC

- coturn single PID 22666 on `192.168.250.42:3478` UDP+TCP.
- Relay range 49160-49200; `external-ip` not set; realm = LAN IP.
- Auth: `use-auth-secret`, `static-auth-secret=<REDACTED>`; app mints short-lived per-tenant HMAC creds.
- No public IP / NAT mapping → **off-LAN WebRTC unreachable** (R4 deferred).
- `TURN_SECRET` unchanged since 2026-11-27 (rotation overdue).

## Asterisk / RTP

- Production PBX: RTP 50000-51000 (1001 ports); lab: 22000-22100.
- Port separation from coturn relay (49160-49200) RESOLVED.
- **Firewall gap:** no rich rule accepting `50000-51000/udp` from LAN.
- `max_contacts` operator = 1 (multi-device impact unknown).

## Automation (crontab, live)

| Schedule | Job | Gated on 0 active calls? |
|---|---|---|
| 30 3 * * * | PG dump (14-day retention) | N/A |
| 45 3 * * * | Cleanup small/old dumps | N/A |
| 0 4 * * * | Recording cleanup (>90d) | N/A |
| */5 * * * * | App health watchdog (`docker restart app`) | **NO** |
| */1 * * * * | PBX reload watcher | **NO** |
| 0 2 * * * | MariaDB mirror sync (`pg2mariadb_sync.sh`) | N/A |

## Security posture (P0)

| P0 | Status |
|---|---|
| P0-1 Widget creds | **LEAK LIVE** — creds in public response |
| P0-2 Records IDOR | Implemented per plan (`qTenant` + ownership, `|| 1` latent) |
| P0-3 Login rate limit | Documented (`loginGuard`, 5 req/min, 15-min lockout); not live-verified |
| P0-4 Socket.IO isolation | Rooms scoped; `|| 1` latent (~15 sites) |
| P0-5 RLS + MariaDB | Live: RLS ON 8 tables, `callcenter` NOBYPASSRLS; `user_groups` policy vacuous |

## Tenancy

- Single tenant (`tenants.id=1`, slug `acme`).
- `tenants.sip_secret` populated.
- Multi-tenancy NOT active; `tenantResolver` inactive.
- **Not ready for 2nd tenant** until `|| 1` fallbacks removed + fail-closed verified.

## Open PO decisions

| Item | Decision needed |
|---|---|
| R4 | Public IP + NAT mapping + `CC_TURN_PUBLIC_IP` |
| R10 | CentOS 7.9 migration approach/timeline |
| R11 | `max_contacts=1` vs multi-device |
| R12 | Concurrent-call ceiling / RTP range |

## Security incident

- **PG `callcenter` password embedded in plain text** in `HANDOFF-REPORT-2026-11-29.md` line 221 (`PGPASSWORD=faa831a4c2f676aa8d4f02b420b66f2ae32c6ad6d927c68d`). Treat value as compromised; rotate `callcenter` DB password; redact/remove secret from docs.
