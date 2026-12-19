#!/bin/bash
# G8 step 5: install STAGING-ONLY pbx_reload script + cron.
# Never touches prod /opt/callcenter-web/pbx_reload.sh or its cron line.
set -eu

# 1) staging reload script (staging paths only)
cat > /opt/ccstaging/pbx_reload_stg.sh <<'EOF'
#!/bin/bash
# pbx_reload_stg.sh — staging deploy: promote spool.gen -> spool -> pbx /etc volume, restart staging pbx.
# Safety: refuses restart if any channel open (0 active calls).
set -eu

PBX=callcenter-staging-pbx-1
VOLDIR=$(docker inspect "$PBX" --format '{{range .Mounts}}{{if eq .Destination "/etc/asterisk"}}{{.Source}}{{end}}{{end}}' 2>/dev/null)
SPPOOL=/opt/ccstaging/pbx-spool
GEN=/opt/ccstaging/pbx-spool.gen

echo "=== staging channels-empty check ==="
CH=$(docker exec "$PBX" asterisk -rx "core show channels concise" 2>/dev/null || true)
if echo "$CH" | grep -qE "channel"; then
  echo "WARN: active channels present; aborting:"; echo "$CH"; exit 1
fi
echo "no active channels"

[ -n "$VOLDIR" ] || { echo "ERROR: /etc/asterisk mount source not found"; exit 1; }

echo "=== promote $GEN -> $SPPOOL -> $VOLDIR ==="
for f in pjsip_tenant.conf extensions_tenant.conf queues_tenant.conf; do
  [ -f "$GEN/$f" ] || continue
  sed 's/\r$//' "$GEN/$f" > "$SPPOOL/$f"
  cp "$SPPOOL/$f" "$VOLDIR/$f"
done

echo "=== restart staging pbx ==="
cd /opt/ccstaging
docker compose -p callcenter-staging restart pbx >/dev/null
sleep 12

echo "=== verify staging tenant endpoints ==="
docker exec "$PBX" asterisk -rx "pjsip show endpoints" 2>/dev/null | grep -oE "Endpoint: +[a-z0-9-]+" | sed 's/^ *//' | sort | head -60
echo "OK staging pbx_reload"
EOF
chmod +x /opt/ccstaging/pbx_reload_stg.sh
echo "installed /opt/ccstaging/pbx_reload_stg.sh"

# 2) append staging cron line (idempotent: skip if present), prod cron untouched
STG_CRON='*/1 * * * * [ -f /opt/ccstaging/pbx-spool.gen/.reload-pending ] && /opt/ccstaging/pbx_reload_stg.sh >> /var/log/cc-pbx-reload-stg.log 2>&1; /bin/rm -f /opt/ccstaging/pbx-spool.gen/.reload-pending'
if crontab -l 2>/dev/null | grep -qF "pbx_reload_stg.sh"; then
  echo "staging cron already present; skipping"
else
  (crontab -l 2>/dev/null; echo "$STG_CRON") | crontab -
  echo "staging cron added"
fi

# 3) ensure spool dirs exist
mkdir -p /opt/ccstaging/pbx-spool /opt/ccstaging/pbx-spool.gen
echo "== crontab now =="
crontab -l
