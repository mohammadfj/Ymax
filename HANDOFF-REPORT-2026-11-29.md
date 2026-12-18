# YMAX VOIP CENTOS — AGENT HANDOFF REPORT (COMPLETE)

**Generated:** 2026-11-29 | **Server:** 192.168.250.42 | **Repo:** C:\Users\someBody\Desktop\voip-centos | **Branch:** master

---

## 1. COMPLETE WORKFLOW (SCHEMATIC)

```
┌─────────────────────────────────────────────────────────────────────┐
│                    YMAX PRODUCTION WORKFLOW                         │
├─────────────────────────────────────────────────────────────────────┤
│                                                                     │
│  STREAM A: DATA MIRROR (PostgreSQL → MariaDB)                      │
│  ─────────────────────────────────────────────────────             │
│  PG16 Primary (5432)  ──pg_dump --inserts──▶  pg2mariadb.py        │
│      callcenter DB                                    │             │
│                                                       ▼             │
│                              MariaDB 5.5.68 (3306)                 │
│                              callcenter DB (utf8mb4)               │
│                                    │                              │
│                                    ▼                              │
│                         Nightly Sync Cron (02:00)                  │
│                         /usr/local/bin/pg2mariadb_sync.sh          │
│                                    │                              │
│                                    ▼                              │
│                         pg2mariadb.lastok (timestamp)              │
│                                                                     │
├─────────────────────────────────────────────────────────────────────┤
│                                                                     │
│  STREAM B: RLS (Row Level Security) — ADR-001                      │
│  ─────────────────────────────────────────────────────             │
│  tools/rls_ddl.sql ──▶ PG16 callcenter DB                          │
│      │                                                             │
│      ├─ ENABLE ROW LEVEL SECURITY on 8 tables                     │
│      ├─ CREATE POLICY tenant_isolation USING (tenant_id =         │
│      │   current_setting('app.tenant_id')::int)                    │
│      ├─ ALTER ROLE callcenter NOBYPASSRLS                          │
│      └─ Backup: /root/backups/pre-rls-2026-11-28.sql              │
│                                                                     │
├─────────────────────────────────────────────────────────────────────┤
│                                                                     │
│  STREAM C: P0 SECURITY HARDENING                                    │
│  ─────────────────────────────────────────────────────             │
│  P0-1: Widget creds leak → FIXED (JSON.parse + Cache no-store)    │
│  P0-2: Records IDOR → VERIFIED (no change needed)                 │
│  P0-3: Rate limit IP spoofing → FIXED (trust proxy=loopback)      │
│  P0-4: Socket.IO tenant rooms → VERIFIED (deferred multi-tenant)  │
│  P0-5: RLS + MariaDB mirror → APPLIED 2026-11-28                   │
│                                                                     │
├─────────────────────────────────────────────────────────────────────┤
│                                                                     │
│  STREAM D: TURN / WEBRTC                                           │
│  ─────────────────────────────────────────────────────             │
│  ✅ coturn on :3478 (single PID)                                   │
│  ✅ lt-cred-mech removed → turnutils_uclient -W PASS               │
│  ✅ Port separation: Asterisk 50000-51000 | TURN 49160-49200      │
│  ⏳ R4: Public IP / NAT → DEFERRED (needs CC_TURN_PUBLIC_IP)       │
│                                                                     │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 2. CURRENT POSITION IN WORKFLOW

| Phase | Status | Notes |
|-------|--------|-------|
| **P0 Security** | ✅ **COMPLETE + SIGNED OFF** | All 5 items done, docs updated |
| **RLS (ADR-001)** | ✅ **APPLIED + VERIFIED** | 8 tables, policies active, role NOBYPASSRLS |
| **MariaDB Mirror (R8)** | ✅ **LIVE + NIGHTLY SYNC** | Cron at 02:00, lastok recorded |
| **TURN LAN** | ✅ **WORKING** | ALLOCATE PASS, no public reachability |
| **R4 Public TURN** | ⏳ **DEFERRED** | Awaits PO decision on public IP/NAT |
| **R10/R11/R12** | ⏳ **OPEN** | Need PO confirmation/capacity planning |

**We are here:** All PO-authorized work executed. Only external dependency is R4.

---

## 3. UPCOMING STAGES

### Immediate (when PO provides):
| Stage | Action | Owner | Time |
|-------|--------|-------|------|
| R4 Enable | Configure NAT + set `CC_TURN_PUBLIC_IP` in `.env` → reload coturn | Agent/PO | 10 min |

### PO-Decision Required:
| Risk | Decision Needed | Impact |
|------|-----------------|--------|
| R11 | `max_contacts=1` → allow multi-device? | PBX config change |
| R12 | 40 RTP ports = ~20 concurrent calls OK? | Capacity planning |
| R10 | CentOS 7.9 EOL migration timeline | OS upgrade project |

### Future Enhancements (Phase 2B):
- DM cross-tenant join check (when tenant 2+ exists)
- TURN credential rotation (cached creds were max-age=120)
- Trust proxy update if Nginx moves off loopback

---

## 4. WORK COMPLETED (BY TEAM/AGENT)

| Date | Task | Artifact / Evidence |
|------|------|---------------------|
| 2026-11-25 | P0-1 Widget creds leak fix | `server.js` line 224, `tenants` row update |
| 2026-11-25 | P0-3 Rate limit IP spoofing | `server.js` line 106, `loginguard.js` line 18 |
| 2026-11-26 | P0-2/4 Verify | Test matrix all green |
| 2026-11-28 | pg2mariadb.py converter v1 | `tools/pg2mariadb.py` commit 59eded5de |
| 2026-11-28 | pg2mariadb.py fix AUTO_INCREMENT+PK inline | Commit 2f6ccccf4 |
| 2026-11-28 | pg2mariadb.py skip PG-only DDL | Commit bd49ea67b |
| 2026-11-28 | MariaDB mirror schema+data load | Server: 15 tables, data verified |
| 2026-11-28 | Nightly sync script deploy | `/usr/local/bin/pg2mariadb_sync.sh` |
| 2026-11-28 | Cron job installed | `0 2 * * * pg2mariadb_sync.sh` |
| 2026-11-28 | RLS DDL applied | 8 tables, `relrowsecurity = t` |
| 2026-11-28 | callcenter NOBYPASSRLS | Superuser execution confirmed |
| 2026-11-28 | P0-5 + R8 docs updated | `P0-SECURITY-FINAL-REPORT.md`, `PRODUCTION-RISK-REGISTER.md` |
| 2026-11-29 | Cron verified + lastok current | `lastok=1795964463` (today) |

---

## 5. WORK REQUIRED (NEXT ACTIONS)

### You (PO) Must Do:
- [ ] **R4:** Provide public IP + NAT mapping for TURN → set `CC_TURN_PUBLIC_IP`
- [ ] **R11:** Confirm `max_contacts` policy (1 vs multi-device)
- [ ] **R12:** Confirm 20-call ceiling acceptable or expand RTP range
- [ ] **R10:** Decide CentOS 7.9 migration approach/timeline

### Agent Can Do (on PO go):
- [ ] R4 implementation (10 min once IP provided)
- [ ] R11 config change in PBX
- [ ] R12 RTP range expansion
- [ ] Phase 2B: DM cross-tenant, credential rotation
- [ ] Any new feature development

---

## 6. CURRENT & POTENTIAL ISSUES

| Issue | Severity | Status | Mitigation / Watch |
|-------|----------|--------|-------------------|
| **R4: No public TURN** | High | DEFERRED | LAN works; public clients fail ICE |
| **CentOS 7.9 EOL** | Medium | OPEN | No security patches after 2024-06-30 |
| **MariaDB 5.5 EOL** | Medium | ACCEPTED | Standby only; consider 10.x upgrade later |
| **pg2mariadb sync failure** | Low | MONITORED | Check `/var/log/pg2mariadb.log` + `lastok` staleness |
| **RLS policy on user_groups** | Low | KNOWN | No `tenant_id` column; covered via FKs |
| **Single TURN instance** | Low | RESOLVED | Was 2 PIDs, now 1 confirmed |
| **Docker Hub sanctions (Iran)** | Medium | WORKAROUND | Using native MariaDB, not containers |

---

## 7. SERVER STATE SNAPSHOT

### Containers (all healthy)
| Container | Status | Ports |
|-----------|--------|-------|
| callcenter-web-app-1 | Up 3h (healthy) | 3006 |
| callcenter-web-pbx-1 | Up 5h (healthy) | 5060, 50000-51000 |
| callcenter-web-turn-1 | Up 43h | 3478, 49160-49200 |
| callcenter-web-nginx-1 | Up 3d (healthy) | 80, 443 |
| ymax-sip-lab-asterisk | Up 42h (healthy) | 5060, 50000-51000 |

### Databases
| DB | Host:Port | DB Name | Charset | Tables | Key Data |
|----|-----------|---------|---------|--------|----------|
| PG 16 (Primary) | 127.0.0.1:5432 | callcenter | UTF8 | 15 | Live app data, RLS active |
| MariaDB 5.5.68 (Mirror) | 127.0.0.1:3306 | callcenter | utf8mb4 | 15 | 1 tenant, 13 calls, 4 users, 12 visitors |

### Cron Jobs
```
0 4 * * *  Recording cleanup (>90d)
*/5 * * * *  Health watchdog (restart app if /health fails)
*/1 * * * *  PBX reload watcher
0 2 * * *  pg2mariadb nightly sync  ← NEW
```

### Key Files on Server
| Path | Purpose |
|------|---------|
| `/root/pg2mariadb.py` | PG→MariaDB converter (v3) |
| `/usr/local/bin/pg2mariadb_sync.sh` | Nightly sync script |
| `/var/lib/pg2mariadb.lastok` | Last successful sync timestamp |
| `/var/log/pg2mariadb.log` | Sync execution log |
| `/root/backups/pre-rls-2026-11-28.sql` | PG backup before RLS |
| `/opt/callcenter-web/.env` | App config (DB_PASS, CC_TURN_PUBLIC_IP pending) |
| `/opt/callcenter-web/turnserver.conf` | coturn config (clean, # comments) |

---

## 8. REPOSITORY STATE

### Commits since P0 baseline (59eded5de)
| Commit | Message | Files |
|--------|---------|-------|
| 2f6ccccf4 | fix AUTO_INCREMENT+PK inline | `tools/pg2mariadb.py` (+51/-7) |
| bd49ea67b | skip PG setval/COMMENT ON | `tools/pg2mariadb.py` (+1/-1) |
| 131998270 | P0 sign-off + RLS + R8 mitigated | `P0-SECURITY-FINAL-REPORT.md`, `PRODUCTION-RISK-REGISTER.md` |

### Key Files Tracked
| File | Purpose |
|------|---------|
| `tools/pg2mariadb.py` | **Core converter** — handles PG→MariaDB translation |
| `tools/rls_ddl.sql` | **RLS DDL** — ADR-001 tenant isolation |
| `P0-SECURITY-FINAL-REPORT.md` | Security audit sign-off |
| `PRODUCTION-RISK-REGISTER.md` | Risk tracking (R1-R12) |
| `turnserver.conf.tmpl` | coturn template (no lt-cred-mech) |
| `CHANGELOG.md` | Version history |

---

## 9. QUICK REFERENCE COMMANDS (FOR NEXT AGENT)

```bash
# Verify mirror sync
ssh root@192.168.250.42 "cat /var/lib/pg2mariadb.lastok; date +%s"

# Check mirror row counts
ssh root@192.168.250.42 "mysql -u root -P3306 callcenter -e 'SELECT TABLE_NAME, TABLE_ROWS FROM information_schema.TABLES WHERE TABLE_SCHEMA=\"callcenter\";'"

# Verify RLS policies
ssh root@192.168.250.42 "PGPASSWORD=[REDACTED — exposed credential, rotated] /usr/local/pgsql16/bin/psql -h 127.0.0.1 -p 5432 -U callcenter -d callcenter -c \"SELECT relname, relrowsecurity FROM pg_class WHERE relrowsecurity;\""

# Manual sync test
ssh root@192.168.250.42 "/usr/local/bin/pg2mariadb_sync.sh"

# View sync log
ssh root@192.168.250.42 "tail -20 /var/log/pg2mariadb.log"

# Container health
ssh root@192.168.250.42 "docker ps --format '{{.Names}} {{.Status}}'"

# TURN test (LAN)
ssh root@192.168.250.42 "docker exec callcenter-web-turn-1 turnutils_uclient -W 192.168.250.42"
```

---

## 10. ESCALATION / CONTACT

- **PO (You):** Final decision on R4, R10, R11, R12
- **Server Access:** SSH `root@192.168.250.42` (key: `id_ed25519_ymax`)
- **DB Credentials:** In `/opt/callcenter-web/.env` (DB_PASS, not CC_DB_PASS)
- **MariaDB User:** `callcenter@127.0.0.1` / `callcenter@localhost` (same pass)
- **PG User:** `callcenter@127.0.0.1:5432` (same pass)

---

**END OF HANDOFF REPORT**
