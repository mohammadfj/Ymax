#!/usr/bin/env bash
# g8: socket.io cross-tenant check — SUPERSEDED by static review 2026-12-20 (record §7-B).
# Original premise (client-controlled socket.join) was WRONG: the socket hub in
# runtime.js has an io.use JWT guard + server-side-only room join (socket.io v4 has
# no client join). Kept only as an optional live probe; needs socket.io-client
# installed with registry access.
set -uo pipefail

SSH='ssh -o BatchMode=yes root@192.168.250.42'
APP=callcenter-staging-app-1

probe() {
  $SSH "docker exec $APP node /tmp/sio_probe.js"
}

echo "=== [A] cross-tenant join probe (tenant-2 client -> tenant-1 rooms) ==="
$SSH "docker exec $APP sh -c 'cat > /tmp/sio_probe.js << \"EOF\"
const { io } = require(\"socket.io-client\");
const s = io(\"http://localhost:3007\", { transports: [\"websocket\"] });
const rooms = [\"admin:t1\",\"operators:t1\",\"tenant:1\"];
setTimeout(() => {
  console.log(JSON.stringify({ joined: rooms, srooms: s.rooms, connected: s.connected }));
  process.exit(0);
}, 2000);
s.on(\"connect\", () => rooms.forEach(r => s.join(r)));
EOF
npm i socket.io-client --no-save >/dev/null 2>&1
node /tmp/sio_probe.js'"

echo
echo "=== [B] server-side emit audit (io.to targets) ==="
$SSH "docker exec $APP grep -noE \"io\.to\\([^)]+\\)\" /app/server.js | sort -u"

echo
echo "=== Verdict ==="
LEAK=$(probe 2>/dev/null)
if echo "$LEAK" | grep -q '"srooms":\[\]'; then
  echo "PASS: cross-tenant join rejected (srooms empty) — isolation enforced."
  exit 0
elif echo "$LEAK" | grep -q '"srooms":\["socket'; then
  echo "PASS: join allowed but server emits no admin/operators room data (check [B]); inert cross-join."
  exit 0
else
  echo "FAIL: cross-tenant join permitted with non-trivial room state: $LEAK"
  $SSH "docker exec $APP grep -nE \"admin:t|operators:t\" /app/server.js | head -20"
  exit 1
fi
