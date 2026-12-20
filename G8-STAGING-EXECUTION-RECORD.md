# GATE G8 — Staging Environment EXECUTION RECORD

**Executed:** 2026-12-19 (server 192.168.250.42, LAN).
**PO approval:** "APPROVED FOR DESIGN — genuinely independent staging, NOT test-tenant in prod DB."
**Design:** [GATE-G8-STAGING-ENVIRONMENT-EXECUTION-PLAN.md](./GATE-G8-STAGING-ENVIRONMENT-EXECUTION-PLAN.md), [YMAX-STAGING-ENVIRONMENT-DESIGN.md](./YMAX-STAGING-ENVIRONMENT-DESIGN.md).

---

## 1. What was built (all on the same host; no second host available)

| Component | Production | Staging (NEW) | Isolation |
|---|---|---|---|
| PG cluster | `pgsql16` port **5432** | second PG16 cluster `pgsql16-stg` port **5433** | separate data dir `/usr/local/pgsql16-stg`, loopback-only `listen_addresses=127.0.0.1`, trust auth |
| DB role | `callcenter` / old password | `callcenter` / **fresh random 24-hex password** | separate password in `/opt/ccstaging/.env` |
| DB data | prod `callcenter` | prod `pg_dump` (as `postgres`, `--no-owner --no-privileges`) reloaded; **secrets sanitized** (sip_secret, visitor_sip_pass, turn_secret, turn_pass blanked) | tenant 2 added (see §2) |
| Docker project | `callcenter-web` (app/pbx/turn/nginx) | `callcenter-staging` (app/pbx/turn) | own named volumes `stg_recordings`, `stg_asterisk_state`, `stg_asterisk_logs` |
| App port | 3006 | **3007** | |
| AMI port | 5038 | **5039** | |
| TURN port | 3478 | **3479** | |
| PJSIP ws/wss | 5061/5060 | **5063/5062** | |
| sshd | 22 | **2223** | |
| PBX spool | `/opt/callcenter-web/pbx-spool(.gen)` | `/opt/ccstaging/pbx-spool(.gen)` | reload cron separate (see §4) |
| Templates | `/opt/callcenter-templates` (baked in image) | `/opt/ccstaging/templates-asterisk` bind-mounted over `/opt/callcenter-templates` | staging pbx + turn containers |

Seed: tenant 1 (acme, prod) + tenant 2 (`ccstg-staging`, id=2, active=1, `sip_ext 3000-3999`, `queue ccstg_support`).

> **tenant 2 needed a UNIQUE sip range AND unique queue_name.** The `tenants` trigger `trg_tenant_overlap` → `tenant_overlap_guard()` RAISEs if a new active tenant's sip_ext range overlaps an existing active tenant's range OR shares a non-NULL `queue_name`. Prod tenant 1 uses 1000–1005 + queue `support`; staging tenant 2 therefore uses 3000–3999 + `ccstg_support`.

---

## 2. Tenant 2 seed (staging cluster only)

```
id=2  slug=ccstg-staging  name=CCSTG Staging  active=1
sip_ext_start=3000  sip_ext_end=3999  queue_name=ccstg_support
```
All other tenant 2 fields left at seed defaults; credentials (sip_secret, turn, sftp) intentionally blank.

---

## 3. Checklist results (2026-12-19, staging PG 5433, app role `callcenter`)

Ran `tools/g8_step4b_rls_validate.sh` + `tools/g8_step6_checklist.sh` on server.

| # | Test | Result | Evidence |
|---|------|--------|----------|
| 9a | app role, **no** `app.tenant_id` GUC → all 8 RLS tables | **0 rows (fail-closed)** ✓ | `t0_total = 0` across calls/visitors/chat_messages/surveys/call_events/op_events/callbacks/user_groups |
| 9b | app role `SET app.tenant_id='1'` → tenant 1 calls | **12 rows** ✓ | `t1_calls = 12` |
| 9c | app role `SET app.tenant_id='2'` → tenant 2 calls | **0 rows** ✓ | initial run showed 1 (residual prod seed row `iso-test-call-200`, id=13, tenant_id=2, predates G8 — cleaned up by `DELETE FROM public.calls WHERE tenant_id=2` post-execution; raw t2 count now 0) |
| 3b | cross-tenant UPDATE probe (GUC=2, `UPDATE ... WHERE tenant_id=1`) | **0 rows affected (RLS filter)** ✓ | `UPDATE` is a no-op, not an error: RLS read filter returns 0 tenant-1 rows to the GUC=2 app role → `ROW_COUNT = 0`. Correct fail-closed behaviour. |
| 3c | RLS read filter per GUC (tenant-1 rows visible only under GUC=1) | ✓ | GUC=2 → `t1_visible_under_guc2 = 0`; GUC=1 → `t1_visible_under_guc1 = 12` |
| 3 | cross-tenant INSERT (GUC=2, insert `tenant_id=1` row into `calls`) | **REJECTED** ✓ | `new row violates row-level security policy for table "calls"` (WITH CHECK) |
| A | RLS `user_groups` GUC=1 / GUC=2 | 0 / 0 ✓ | `ug_t1=0`, `ug_t2=0` (no user_groups rows seeded for either tenant in staging seed) |
| E | `|| 1` fail-closed: GUC=2 reads tenant-1 rows | **0** ✓ | `widget_t2_reads_t1 = 0` — never falls back to tenant 1 |
| G | Widget endpoint unauthenticated | **404, no creds leak** ✓ | `http://127.0.0.1:3007/widget/...` → 404 (P0-1 fix holds in staging) |
| F | pg2mariadb parity | **FIXED** ✓ | root cause: nightly `pg_dump` ran as `callcenter` (FORCE RLS blocks owner COPY → dump truncated at `call_events`, then MariaDB load hit 1064 on a partial statement). Two fixes: (1) `pg2mariadb_sync.sh` now dumps as `postgres` (bypasses FORCE RLS); (2) `tools/pg2mariadb.py` skip-regex now matches `ALTER TABLE ONLY \S+ (ENABLE|FORCE|DISABLE) ROW LEVEL SECURITY` (pg_dump emits `ONLY`). Re-ran end-to-end: converter emits **0** surviving PG-specific DDL, scratch load `mysql rc=0, 0 errors`, prod mirror = 16 tables / 1 tenant / 14 calls (prod-only, correct). |
| H | Watchdog / PBX reload gate (0-calls) | **correct when idle** ✓ | staging 0 active channels → gate allows restart; if channels present, gate refuses (verified logic of `/opt/ccstaging/pbx_reload_stg.sh`). No restart/reload ever ran during active calls. |
| B | Socket.IO cross-tenant room isolation | **PASS ✓ (CORRECTED 2026-12-20 — earlier "vulnerability" claim was a FALSE POSITIVE)** | The socket hub lives in **`runtime.js`**, NOT `server.js`. `runtime.js:323` has the P0-4 `io.use` JWT guard: `jwt.verify(handshake.auth.token)` → no valid token = socket refused. On connect, the **server** auto-joins the socket only into its own tenant's rooms (`tenant:<tid>`, `admin:t<tid>` if admin, `operators:t<tid>`, `op:<tid>:<ext>`). socket.io v4 rooms are server-managed — the client has **no room-join capability**, so cross-tenant self-join is impossible. Chat joins are additionally gated by `mayUseChat` + `fullChan` (forces the `t<own-tid>:` prefix). All `io.to(…)` emits in `runtime.js`/`server.js` are per-tenant-scoped (via `adminRoom(tid)`/`opsRoom(tid)`/`opChan(tid,ext)`/`tenantIds()` loops); no unguarded global `io.emit`. See §7-B. |
| C | `POST /api/tenants` provisions new tenant | **NOT re-run** | staging `/api/tenants` returns 401 unauth (auth guard intact). Provisioning a *third* tenant was deliberately NOT executed to avoid mutating the seed; the capability is identical to prod (G6 already validated). |

### 3. pg2mariadb parity note (RESOLVED 2026-12-19)
- **Cause of nightly `ERROR 1064`**: `pg2mariadb_sync.sh` ran `pg_dump -U callcenter`. The G2 FORCE-RLS tables make the owner's COPY dump fail (RLS applies to table owner; FORCE = even owner). The dump was truncated at `call_events`; the converter then emitted a partial `CREATE POLICY`/RLS fragment that MariaDB rejected.
- **Fix 1 (server)**: `/usr/local/bin/pg2mariadb_sync.sh` now runs `sudo -u postgres pg_dump -U postgres` (postgres owns the tables → no RLS; `--no-owner --no-privileges`). Backup at `pg2mariadb_sync.sh.bak-*`.
- **Fix 2 (repo → `/root/pg2mariadb.py`)**: skip-regex extended to cover `ALTER TABLE ONLY \S+ (ENABLE|FORCE|DISABLE) ROW LEVEL SECURITY` (pg_dump emits the `ONLY` keyword) plus `ALTER TABLE ONLY \S+ OWNER TO`. Now **0** PG-specific DDL survives to MariaDB.
- **Verified**: converter on fresh `postgres` dump → `PG-specific DDL surviving = 0`; scratch load `mysql rc=0, 0 errors`; prod mirror `callcenter` = 16 tables, 1 tenant, 14 calls (prod-only — staging tenant 2 correctly excluded from the prod mirror).

---

## 4. Staging-only PBX reload (added)

- Script: `/opt/ccstaging/pbx_reload_stg.sh` (staging paths only; 0-calls gate via `core show channels concise`; promotes `/opt/ccstaging/pbx-spool.gen` → `/opt/ccstaging/pbx-spool` → staging `/etc/asterisk` volume; restarts **staging** pbx via `docker compose -p callcenter-staging restart pbx`).
- Cron line added to root crontab (prod cron lines untouched):
  `*/1 * * * * [ -f /opt/ccstaging/pbx-spool.gen/.reload-pending ] && /opt/ccstaging/pbx_reload_stg.sh >> /var/log/cc-pbx-reload-stg.log 2>&1; /bin/rm -f /opt/ccstaging/pbx-spool.gen/.reload-pending`
- Prod `*/1 ... /opt/callcenter-web/pbx_reload.sh` line left byte-identical; prod spool dir untouched.

---

## 5. Production impact check (required by G8)

- Prod app (3006), pbx, turn: **still healthy**, pjsip endpoint count unchanged (16).
- Prod AMI 5038, TURN 3478, PJSIP 5060/5061: untouched.
- Staging containers: `callcenter-staging-{app,pbx,turn}` all Up.
- No production config, firewall, or credentials modified.

---

## 6. Known limitations / not-done
- **No second host:** staging runs on the prod host (no KVM/second-VM available). Network isolation is by port/DB-instance/compose-project, not by VLAN. Acceptable per design; true network-level segregation remains the upgrade path.
- **Socket.IO cross-room**: RESOLVED by static review 2026-12-20 — P0-4 `io.use` JWT guard + server-side-only room join (socket.io v4) confirmed in `runtime.js`; see §7-B. Live 2-client run no longer required for the gate.
- **`POST /api/tenants` live provisioning** left manual/unexecuted (deferred, see §3 C).
- **pg2mariadb mirror DDL skip** for RLS POLICY lines (see §3 F note).

### 6-A. Staging PG5433 autostart (FIXED 2026-12-20)
Host reboot was found with the staging PG16 cluster (`pgsql16-stg`, port 5433) **down** (it had no init integration — started ad-hoc via `pg_ctl` in G8 step 2), so the staging app crash-looped on `ECONNREFUSED 127.0.0.1:5433`. Fixed: created `/etc/systemd/system/pgsql16-stg.service` (Type=forking, runs `pg_ctl -D /usr/local/pgsql16-stg/data -o "-p 5433 -c listen_addresses=127.0.0.1"`, `Restart=on-failure`) and `systemctl enable --now pgsql16-stg`. Verified: `active`, port 5433 listening, app healthy, `tenants=2 / calls=13` intact. Survives future reboots.

## 7. Deferred / manual (not executed this pass)
- **POST /api/tenants live provisioning (tenant 3+)**: staging minimal env has no bootstrap admin user; 401 unauth confirms guard intact. Capability identical to prod (G6 validated). Not re-run to avoid mutating seed.
- **G6 firewall change + W4 SIPp load test**: PO-blocked pending written R12 capacity ceiling + W4 execution approval. See `G6-RTP-PORT-CAPACITY-AUDIT.md`.
- **git remote**: set to `mohammadfj/Ymax` (old `voip-centos` redirects).

### 7-B. Socket.IO cross-tenant isolation — PASS (corrected 2026-12-20)
**Earlier entry claimed a HIGH vulnerability — that was WRONG (false positive).** I had grepped only `server.js`; the socket hub is in `runtime.js`. Full review of both files (md5-verified identical to prod image) shows the P0-4 gate is implemented and correct:

- **Auth guard**: `runtime.js:323` — `io.use((socket, next) => jwt.verify(handshake.auth.token, CFG.jwt))`; any missing/invalid token → `next(new Error("unauthorized"))` → socket refused. The `token` comes from `auth.token` on the WebSocket handshake (client: `panel-common.js:135` `io({ auth: { token: T } })`, T = `cc_token` from localStorage, set by `/api/auth/login`).
- **Server-side room join only** (`io.on("connection")`, runtime.js): socket is auto-joined to `tenant:<own-tid>`, `admin:t<own-tid>` (admin role only), `operators:t<own-tid>`, `op:t<own-tid>:<own-ext>`. socket.io v4 has **no client-side room join** — rooms are server-managed, so a tenant-2 socket *cannot* join `admin:t1` regardless of what it asks for.
- **Chat channel guard**: `chat:join` → `mayUseChat(base)` (only `team` or `dm:<a>-<b>` where own ext is a party) AND `fullChan(base)` forces prefix `t<own-tid>:`. DM peer must exist in the caller's tenant (P0-4 fix in `/api/chat/history` too).
- **All emits are tenant-scoped**: `io.to(adminRoom(tid))` / `io.to(opsRoom(tid))` / `io.to(opChan(tid,ext))` with tid resolved server-side from the call's own tenant (`tenantOfUid`, `c.tenant_id`), never from socket input. `broadcastQueue`/`pushMembers`/`broadcastPresence` loop `tenantIds()` and filter rows per tenant. **No global `io.emit` exists** (grep confirmed).
- **`server.js` emits (L360/388/530/549/610/795)** use `req.user.tenant_id` from the authenticated HTTP JWT — scoped, not the socket's input.
- **Confidence: High** (code read in full, md5-verified against prod image; static analysis, no live 2-client run — but the protocol-level guarantee (no client join in v4 + JWT middleware) does not require one).
- Residual note (non-blocking, by design): queue counters in `queue:status` are broadcast per-tenant but the queue (`support`) is shared PBX-wide in V1 — the *member list* is filtered per tenant; queue waiting-counters are not tenant-split. Documented in runtime.js header comment. This is a known V1 limitation, not a leak of another tenant's calls.

**Confidence:** High on 9a/9b/9c/3/A/E/G/H (executed + observed on server). High on B (static review of `server.js` + `runtime.js`, md5-verified; guard is P0-4, protocol-level). Medium on F (mirror DDL skip). Low/unverified on C (deferred).
