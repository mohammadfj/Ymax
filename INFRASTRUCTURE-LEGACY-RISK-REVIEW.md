# INFRASTRUCTURE-LEGACY-RISK-REVIEW (WS-09)

**Audit date:** 2026-11-29 | **Mode:** read-only | **Live access:** available (rpm, docker, systemctl)
**Verdict:** Two EOL components in production: **CentOS 7.9 (EOL 2024-06-30)** and **MariaDB 5.5.68 (EOL, no security updates since ~2017/2018)**. Both accepted as risk in the register; migration strategy not yet defined. Docker Hub sanctions block container-based MariaDB — native install used as workaround.

---

## 1. Component inventory (OBSERVED live where marked)

| Component | Version | Status | Label |
|---|---|---|---|
| OS | CentOS 7.9 | **EOL 2024-06-30** | OBSERVED (DOCUMENTED in status docs) |
| MariaDB (native) | 5.5.68-1.el7 | **EOL** | OBSERVED (`rpm -q mariadb-server`) |
| PostgreSQL | 16 (`/usr/local/pgsql16`) | Supported to 2031 | OBSERVED (binary path) |
| Asterisk | 20.21.0 | Supported | OBSERVED (`core show version`) |
| coturn | 4.6.1 | Supported | DOCUMENTED |
| Node.js (app) | 20.x | LTS (active until 2026-04, then maintenance) | OBSERVED (version reported in /health "3.0.1" app) |
| Nginx (container) | UNKNOWN | — | UNKNOWN (not re-verified live) |
| Docker | UNKNOWN | — | UNKNOWN (`docker --version` not re-captured this session) |
| OpenSSH | 7.4 (el7) | Old but patched by distro | DOCUMENTED |

## 2. EOL risk assessment

### CentOS 7.9 (R10)
- No security updates since 2024-06-30.
- Exposure: host runs PG16 (host-native, systemd service), MariaDB (host-native), firewalld, cron — all outside Docker. **Host-level CVEs go unpatched.**
- Docker containers are isolated (mitigates some host attack surface); PG16/MariaDB bind to 127.0.0.1 (reduces network exposure) but SSH (port 22) is exposed on LAN with old OpenSSH 7.4.
- **Migration options:** (a) upgrade to RHEL/CentOS Stream 9/10 or Rocky/Alma 9; (b) containerize PG+MariaDB (Docker Hub sanctions block MariaDB image pulls — need air-gapped image or registry); (c) move to new hardware/VM.
- **Timeline:** undefined (PO decision, R10).

### MariaDB 5.5 (R8 mitigated, version risk open)
- End of life; no security patches; missing `utf8mb4` index optimizations, no modern replication.
- **Risk:** as backup-only safety net, acceptable short-term; unacceptable long-term (mirror could carry vulnerabilities).
- **Migration:** upgrade to MariaDB 10.x/11.x on host (native upgrade in-place or fresh install); 5.5→10.x upgrade path is well-supported but **must be tested on a copy first**.

## 3. Docker Hub sanctions (Iran) — ongoing operational constraint

- `docker login` → 403 (sanctions); `mirror.gcr.io` → 403.
- **Current workaround:** native MariaDB (installed via el7 yum repo), PG16 from source (`/usr/local/pgsql16`).
- **Impact:** any future container addition (monitoring, new services, MariaDB 10.x container) requires air-gapped images or private registry access.

## 4. Backup & monitoring mechanisms (OBSERVED)

| Mechanism | Status |
|---|---|
| Nightly PG `pg_dump` (03:30, 14-day retention) | Working (auto-db-2026-11-29.sql present, 50KB) |
| MariaDB nightly mirror (02:00) | **Failed Nov 29** (lastok ~26h stale) |
| Recording cleanup (04:00) | Working |
| App watchdog (5-min) | Working but ungated |
| PBX reload watcher (1-min) | Working but ungated |
| Monitoring/observability | **None** — no Prometheus/health dashboard; only cron + manual curl |
| Alerting | **None** — no alert on sync failure, health failure, or lastok staleness |

## 5. Migration strategy (PLAN ONLY — do not execute)

| Phase | Action | Effort | Risk |
|---|---|---|---|
| 1 | Test MariaDB 10.11 upgrade on a scratch VM/copy | Low | Low |
| 2 | Define target OS (Rocky 9 / Alma 9) + migration window | Medium | Medium |
| 3 | Air-gap images (MariaDB, Nginx, app) for sanctions-proof deploys | Medium | Low |
| 4 | Host OS migration (PG16 source install re-test, MariaDB upgrade, Docker re-verify) | High | High |
| 5 | Add minimal monitoring (lastok age alert, /health alert, cron failure capture) | Low | Low |

**Do not combine OS migration with MariaDB upgrade or multi-tenant activation in one window.**

## 6. Findings

**INFRA-01 (OBSERVED, medium):** CentOS 7.9 EOL — no host security patches (R10, PO decision).
**INFRA-02 (OBSERVED, medium):** MariaDB 5.5 EOL — backup-only acceptable short-term, must upgrade eventually.
**INFRA-03 (OBSERVED, medium):** No monitoring/alerting on sync, health, or cron failures.
**INFRA-04 (DOCUMENTED, low):** Docker Hub sanctions — operational constraint on all future container work.

**Evidence:** `rpm -q mariadb-server mariadb`; `systemctl is-active mariadb`; `docker exec ... asterisk -x 'core show version'`; `/root/backups/` listing; `PRODUCTION-RISK-REGISTER.md` R10.