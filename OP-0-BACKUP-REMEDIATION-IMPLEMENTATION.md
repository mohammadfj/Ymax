# OP-0 Backup Remediation — Implementation

Repository-level implementation of the OP-0 backup fix. **Nothing deployed to Production.** No cron change, no database change, no service restart.

## 1. Root cause (OBSERVED 2026-12-21/22/30)

`pg_dump -h 127.0.0.1 -p 5432 -U callcenter -d callcenter` → **rc=1**, error on `call_events`:
`query would be affected by row-level security policy`. PG16: **FORCE ROW LEVEL SECURITY overrides the table-owner exemption**. The nightly 3:30 cron (`-U callcenter`) therefore writes a partial 23,553 B file and exits 1; the 4:45 prune (`-size -10k -delete`) does **not** remove it (threshold 10,240 B). Result: partials masquerade as current backups; last complete dump remains 2026-12-19 (57,401 B).

## 2. Executed role decision

| role | superuser | bypassrls | `pg_dump` result |
|---|---|---|---|
| `callcenter` | f | f | rc=1 (FORCE RLS blocks owner dump) |
| `postgres` | t | t | **superuser bypassrls=t is NOT overridden by FORCE RLS** ⇒ complete dump |

Default in the script: `PGUSER=postgres`. If the PO prefers a least-privilege dedicated role: `CREATE ROLE backup_role WITH LOGIN; GRANT BYPASSRLS ON ROLE backup_role;` + read grants, then set `PGUSER=backup_role`. Either way `pg_hba` must allow it for loopback (verify with `pg_hba_file` — OBSERVED prod data dir is `/var/lib/pgsql16/data`).

## 3. What was implemented

`tools/backup/cc_pg_backup.sh` — new POSIX-bash script (runs on Linux target; tested on Windows Git Bash sandbox):

1. **Correct role** — env-overridable `PGUSER` (default `postgres`).
2. **Exit-code handling** — rc of `pg_dump` captured; nonzero ⇒ exit 1, partial removed.
3. **Temp-file generation** — dumps to `auto-db-<date>.sql.partial`, never the final name.
4. **Atomic publication** — `mv` (same filesystem) only after all integrity checks pass.
5. **Incomplete-output cleanup** — on any failure path the `.partial` is `rm -f`'d.
6. **Structured logging** — `/var/log/cc-pg-backup.log`, lines `ts [LEVEL] ...` (OK / dump_failed / publish failed / retention / lock events).
7. **Restrictive permissions** — `chmod 600` on published `.sql` + `.sha256`.
8. **Concurrent-run protection** — `flock` when available, else atomic `mkdir` lock dir with stale-holder PID detection (`CC_LOCK=auto|flock|dir`).
9. **Filesystem error handling** — `mkdir -p`/`[ -x pg_dump ]` preflight ⇒ exit 4; publish-failure path ⇒ exit 2 with partial removed.
10. **Integrity validation** — triple gate: rc=0 **AND** size>0 **AND** last-4KB contains pg_dump's `PostgreSQL database dump complete` marker (a truncated dump can never reach it).
11. **Checksum metadata** — `sha256` sidecar per published file.
12. **Retention that never removes the last verified good backup** — prunes only files that (a) have a `.sha256` sidecar, (b) are older than `RETAIN_DAYS`, and (c) are **not** the newest verified file. Keyed on **verification**, deliberately NOT on file size (a fixed 100k threshold would delete the 57,401 B known-good 12-19 dump — contradiction raised in the directive and resolved this way).
13. **Previous good preserved on new failure** — the failure path touches only its own `.partial`.
14. **Clear failure reporting** — distinct exit codes 1/2/3/4 + log lines; a partial is **never** published under the success filename.

Legacy dumps without a `.sha256` sidecar are **never** touched (implementation must not delete existing backups).

## 4. Tests — `tools/backup/test_cc_pg_backup.sh`

Mock `pg_dump` (no real database; `MOCKMODE=ok|fail|partial|empty`), fresh sandbox per test, portable `CC_LOCK=dir` on Windows.

**Result: PASS=26 FAIL=0** (executed 2026-12-30 in Windows Git Bash sandbox).

| # | scenario | asserts |
|---|---|---|
| T1 | success | exit 0, no `.partial` left, final+`.sha256` exist, restrictive perms, checksum matches |
| T2 | pg_dump rc=1 | exit 1, partial removed, today final absent, last good preserved |
| T3 | partial output (rc=0, truncated, no marker) | exit 1, nothing published |
| T4 | empty output | exit 1, nothing published |
| T5 | pg_dump missing | exit 4 |
| T6 | concurrent run (live lock held) | exit 3 |
| T7 | retention with 3 states | old-verified pruned, newest kept, unverified legacy untouched |
| T8 | `RETAIN_DAYS=0` edge | newest verified still survives |
| T9 | logging | `INFO OK` and `dump_failed` lines written |
| T10 | interrupted-partial recovery | pre-seeded `.partial` removed, run succeeds |
| T11 | stale lock (dead holder PID) | lock stolen, exit 0 |
| T12 | live lock (alive holder) | exit 3 |

Coverage gaps vs. the directive's checklist — flagged, not passed:
- **Insufficient disk space** — T11 approximates via read-only dir (publish failure); a true ENOSPC test needs a size-capped filesystem (`dd`-limited loopback on Linux) ⇒ **requires Staging**.
- **Real pg_dump + FORCE RLS end-to-end** — mocked here ⇒ **requires Staging** (dump staging PG 5433 with the real binary).
- `chmod 600` semantics on NTFS are not enforced (Windows reports 644); the script's `chmod 600` is correct on the Linux target. T1 asserts host-appropriate values only.

## 5. Cron integration (prepared, NOT installed)

Cron is **not version-controlled** in this repo (it lives on the host root crontab; OBSERVED 2026-12-22). Proposed entry (deployment doc step, requires PO approval):

```
# 3:30 nightly verified PG backup (OP-0) — replaces the broken -U callcenter line
30 3 * * * PGPASSFILE=/root/.pgpass /opt/ymax-tools/backup/cc_pg_backup.sh >> /var/log/cc-pg-backup.log 2>&1
```

Deployment steps (each a separate approved PO action):
1. Copy `tools/backup/cc_pg_backup.sh` → `/opt/ymax-tools/backup/` on host; `chmod 700`.
2. Take **one manual full dump** first: `PGUSER=postgres` run ⇒ `auto-db-$(date).sql` published + verified.
3. Back up current crontab (`crontab -l > /root/crontab.pre-op0.bak`).
4. Replace the 3:30 line; remove/adjust the 4:45 prune line (retention is now inside the script; legacy `-size -10k -delete` must go, otherwise it deletes the new 23KB partials **and** could hit a small legitimate dump — the script's retention is the single source of truth).
5. Next-morning check: `tail /var/log/cc-pg-backup.log`, verify `auto-db-<today>.sql` + `.sha256` exist and rc=0.

Rollback: restore `crontab.pre-op0.bak` lines (the old broken 3:30 line — acceptable since OP-0 was already broken before).

## 6. Status

| layer | state |
|---|---|
| Repository implementation | **complete** |
| Automated tests | **26/26 passed** (sandbox, mocked pg_dump) |
| Staging validation | **pending** (real pg_dump + ENOSPC + pg_hba auth path) |
| Production deployment | **pending PO approval** (5-step plan above) |
| PO decisions required | role choice (`postgres` vs least-priv `backup_role`), cron install approval, prune-line removal approval |
