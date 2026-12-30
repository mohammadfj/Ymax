# OP-0 Backup Validation Report

Execution: 2026-12-30, Windows Git Bash sandbox, `bash tools/backup/test_cc_pg_backup.sh`.
Mocked `pg_dump` (MOCKMODE); no real database touched; no Production access.

## Result

```
PASS=26 FAIL=0
```

Per-test detail:

| test | scenario | exit | asserts | result |
|---|---|---|---|---|
| T1 | success | 0 | final+sha256 published, perms restrictive, checksum match, no .partial | PASS |
| T2 | pg_dump rc=1 | 1 | partial removed, no today final, last good preserved | PASS |
| T3 | partial output (rc=0) | 1 | marker gate rejects truncated dump | PASS |
| T4 | empty output | 1 | size gate rejects | PASS |
| T5 | pg_dump missing | 4 | config preflight | PASS |
| T6 | live lock held | 3 | concurrency guard | PASS |
| T7 | retention | 0 | old-verified pruned, newest kept, legacy untouched | PASS |
| T8 | retain=0 | 0 | newest verified survives | PASS |
| T9 | logging | 0/1 | `INFO OK` + `dump_failed` present | PASS |
| T10 | stale .partial pre-seeded | 0 | recovered & published | PASS |
| T11 | stale lock dir | 0 | stolen, run ok | PASS |
| T12 | live lock re-check | 3 | guard consistent | PASS |

## NOT covered by sandbox tests (must be covered in Staging)

1. Real `/usr/local/pgsql16/bin/pg_dump` against PG16 staging cluster 5433 (auth path: trust vs pgpass; FORCE RLS bypass via `postgres` role).
2. ENOSCP / size-capped filesystem for the publish path.
3. `flock` (Linux) concurrency — sandbox used the `CC_LOCK=dir` fallback.
4. Cron scheduling + first-morning log inspection.

## Production status

**Production backup is NOT fixed.** Repository implementation + sandbox tests only. Production fix requires the 5-step deployment in `OP-0-BACKUP-REMEDIATION-IMPLEMENTATION.md` §5, each step a separately PO-approved action. Last known-good prod dump remains `auto-db-2026-12-19.sql` (57,401 B) as of 2026-12-30.

## PO re-verify checklist

- Role choice: `postgres` (superuser, bypassrls=t — OBSERVED) vs dedicated `backup_role` (BYPASSRLS grant, least-privilege).
- Whether the 4:45 legacy prune line is removed at deployment (it would otherwise compete with the script's retention).
- First post-deployment: confirm `auto-db-<day>.sql` size ≈ 57k–60k (full dump), not 23,553 B.
