#!/usr/bin/env bash
# cc_pg_backup.sh — YMax OP-0: atomic, verified PostgreSQL backup.
#
# Design (see OP-0-BACKUP-REMEDIATION-IMPLEMENTATION.md):
#   - dump as a BYPASS-RLS-capable role (default: postgres; superuser bypassrls=t,
#     which FORCE ROW LEVEL SECURITY does NOT override) -> complete dump
#   - write to .partial temp file; verify rc=0 + non-empty + pg_dump completion
#     marker, then atomic rename to the final name. A partial dump is NEVER published.
#   - publish sha256 sidecar + 0600 perms
#   - retention deletes only VERIFIED files (sha256 sidecar present) older than
#     RETAIN_DAYS, and never the newest verified backup. Keyed on verification,
#     NOT file size (a naive 100k threshold would kill the 57,401 B known-good
#     2026-12-19 dump). Unverified legacy files are never touched.
#   - concurrency guard (flock when available, else atomic mkdir lock)
#
# Config via environment (all overridable for tests):
#   PGBIN_DIR /usr/local/pgsql16/bin   PGHOST 127.0.0.1  PGPORT 5432
#   PGUSER postgres                     PGPASSFILE /root/.pgpass (if pg_hba not trust)
#   PGDATABASE callcenter               BACKUP_DIR /root/backups
#   LOG_FILE /var/log/cc-pg-backup.log  RETAIN_DAYS 14
#   LOCK_FILE $BACKUP_DIR/.cc_pg_backup.lock
#   CC_LOCK auto|flock|dir             (tests use: dir)
#
# Exit codes: 0=ok  1=dump failed (partial removed, last good preserved)
#             2=publish failed   3=locked (concurrent run)   4=config/env error
set -u

PGBIN_DIR=${PGBIN_DIR:-/usr/local/pgsql16/bin}
PGHOST=${PGHOST:-127.0.0.1}
PGPORT=${PGPORT:-5432}
PGUSER=${PGUSER:-postgres}
PGDATABASE=${PGDATABASE:-callcenter}
BACKUP_DIR=${BACKUP_DIR:-/root/backups}
LOG_FILE=${LOG_FILE:-/var/log/cc-pg-backup.log}
RETAIN_DAYS=${RETAIN_DAYS:-14}
LOCK_FILE=${LOCK_FILE:-$BACKUP_DIR/.cc_pg_backup.lock}
CC_LOCK=${CC_LOCK:-auto}
PGBIN="$PGBIN_DIR/pg_dump"

log(){ printf '%s [%s] %s\n' "$(date -u +%FT%TZ)" "$1" "$*" >> "$LOG_FILE" 2>/dev/null || true; }

mkdir -p "$BACKUP_DIR" || { log FATAL "cannot create $BACKUP_DIR"; exit 4; }
[ -x "$PGBIN" ] || { log FATAL "pg_dump not found/executable at $PGBIN"; exit 4; }

# --- 1. concurrency guard ------------------------------------------------------
LDIR="${LOCK_FILE}.d"
use_flock(){ case "$CC_LOCK" in auto) command -v flock >/dev/null 2>&1 && [ -z "${CC_FORCE_NOFLOCK:-}" ] && return 0;; flock) command -v flock >/dev/null 2>&1;; esac; return 1; }
if use_flock; then
  exec 9>"$LOCK_FILE" || { log FATAL "cannot open lock $LOCK_FILE"; exit 4; }
  flock -n 9 || { log WARN "backup skipped: another run holds the lock"; exit 3; }
else
  # portable: atomic mkdir; stale lock detected via holder PID
  if mkdir "$LDIR" 2>/dev/null; then : > "$LDIR/pid"; printf '%s' "$$" > "$LDIR/pid"
  elif [ -f "$LDIR/pid" ]; then
    H=$(cat "$LDIR/pid" 2>/dev/null)
    if [ -n "$H" ] && ! kill -0 "$H" 2>/dev/null; then
      log WARN "stealing stale lock (holder pid $H dead)"
      rm -rf "$LDIR" || { log FATAL "cannot remove stale lock"; exit 4; }
      mkdir "$LDIR" || { log WARN "backup skipped: lost lock race"; exit 3; }
      printf '%s' "$$" > "$LDIR/pid"
    else
      log WARN "backup skipped: another run holds the lock"
      exit 3
    fi
  else
    log WARN "backup skipped: cannot create lock dir (busy or unreadable)"
    exit 3
  fi
fi

STAMP=$(date +%F)
FINAL="$BACKUP_DIR/auto-db-$STAMP.sql"
TMP="$FINAL.partial"
SHA="$FINAL.sha256"

# --- 2. recovery: clean leftover .partial from an interrupted previous run -----
[ -e "$TMP" ] && rm -f "$TMP" && log WARN "removed stale partial from interrupted previous run"

# --- 3. dump to temp file ------------------------------------------------------
log INFO "dump start user=$PGUSER db=$PGDATABASE"
if "$PGBIN" -h "$PGHOST" -p "$PGPORT" -U "$PGUSER" -d "$PGDATABASE" > "$TMP" 2>>"$LOG_FILE"; then
  RC=0
else
  RC=$?
fi
SIZE=$(wc -c < "$TMP" 2>/dev/null || echo 0)
SIZE=${SIZE//[^0-9]/}

# --- 4. verify integrity before publishing ------------------------------------
# pg_dump plain format ends with this marker; a truncated dump never reaches it.
MARKER=0
tail -c 4096 "$TMP" 2>/dev/null | grep -qF "PostgreSQL database dump complete" && MARKER=1

if [ "$RC" -eq 0 ] && [ "$SIZE" -gt 0 ] && [ "$MARKER" -eq 1 ]; then
  # --- 5. atomic publish + integrity metadata + restrictive perms -----------
  SUM=$(sha256sum "$TMP" | awk '{print $1}')
  if mv -f "$TMP" "$FINAL" && printf '%s  %s\n' "$SUM" "$(basename "$FINAL")" > "$SHA"; then
    chmod 600 "$FINAL" "$SHA" 2>/dev/null
    log INFO "OK size=$SIZE sha256=$SUM file=$FINAL"
  else
    rm -f "$TMP"
    log ERROR "publish failed; partial removed; last good backup preserved"
    exit 2
  fi
else
  # dump failed or output invalid: never publish; remove partial; exit nonzero.
  rm -f "$TMP"
  log ERROR "dump_failed rc=$RC size=$SIZE marker=$MARKER; partial removed; last good backup preserved"
  exit 1
fi

# --- 6. retention: verified-only, never the newest verified -------------------
# Known-good pre-existing dumps WITHOUT a .sha256 sidecar are NEVER touched
# (implementation must not delete existing backups).
NEWEST=""
for f in "$BACKUP_DIR"/auto-db-*.sql.sha256; do
  [ -e "$f" ] || continue
  NEWEST="$(basename "$f")"
done
NEWEST="${NEWEST%.sha256}"
GOOD_COUNT=0
for f in "$BACKUP_DIR"/auto-db-*.sql.sha256; do
  [ -e "$f" ] || continue
  GOOD_COUNT=$((GOOD_COUNT+1))
  base="${f%.sha256}"; name="$(basename "$base")"
  [ "$name" = "$NEWEST" ] && continue
  if [ -n "$(find "$base" -mtime +"$RETAIN_DAYS" 2>/dev/null)" ]; then
    rm -f "$base" "$f" && log INFO "retention removed $name (older than ${RETAIN_DAYS}d)"
  fi
done
[ "$GOOD_COUNT" -eq 0 ] && log WARN "retention: no verified backups found yet; nothing pruned (legacy files untouched)"
# stale partials (crash during publish) older than 1 day
find "$BACKUP_DIR" -maxdepth 1 -name 'auto-db-*.sql.partial' -mtime +1 -delete 2>/dev/null
log INFO "done retained_count=$GOOD_COUNT"
exit 0
