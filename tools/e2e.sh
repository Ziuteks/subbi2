#!/bin/zsh
# Testy E2E jednym poleceniem na podłączonym iPhonie (odblokowanym).
# Domyślnie z serwerem używanym przez aplikację (Render); inny: SUBBI_E2E_SERVER=http://…:3000 tools/e2e.sh.
# Dla adresu lokalnego skrypt uruchamia backend z ../subbi-backend (jeśli nie działa) i wyłącza go po testach.
#
#   tools/e2e.sh                      – wszystkie testy E2E
#   tools/e2e.sh testE2EAddSubscription  – jeden test
set -euo pipefail

APP_DIR=${0:A:h:h}
BACKEND_DIR=${SUBBI_BACKEND_DIR:-$APP_DIR/../subbi-backend}
SERVER=${SUBBI_E2E_SERVER:-https://subbi-backend.onrender.com}
ONLY=subbiUITests/EndToEndTests${1:+/$1}

# Pierwszy podłączony iPhone (fizyczny).
UDID=$(xcrun devicectl list devices 2>/dev/null | awk '/connected/ && /physical/ {for (i=1;i<=NF;i++) if ($i ~ /^[0-9A-F]{8}-[0-9A-F]{16}$/) print $i}' | head -1)
[[ -n $UDID ]] || { echo "Nie znaleziono podłączonego iPhone'a."; exit 1; }

STARTED=""
if [[ $SERVER == *localhost* || $SERVER == *.local:* || $SERVER == http://192.168.* || $SERVER == http://10.* ]] \
   && ! curl -sf -m 2 http://localhost:3000/health >/dev/null; then
  echo "Uruchamiam backend ($BACKEND_DIR)…"
  (cd "$BACKEND_DIR" && npm run dev >/tmp/subbi-backend-e2e.log 2>&1) &
  STARTED=$!
  for _ in {1..60}; do curl -sf -m 1 http://localhost:3000/health >/dev/null && break; sleep 1; done
  curl -sf -m 2 http://localhost:3000/health >/dev/null || { echo "Backend nie wystartował – zob. /tmp/subbi-backend-e2e.log"; exit 1; }
fi
# Zatrzymuje backend uruchomiony przez skrypt razem z procesami potomnymi (npm → nest --watch → node).
killtree() { local c; for c in $(pgrep -P "$1"); do killtree "$c"; done; kill "$1" 2>/dev/null || true; }
cleanup() { [[ -n $STARTED ]] && killtree "$STARTED"; true; }
trap cleanup EXIT

# Budzi serwer (uśpiony na Renderze odpowiada dopiero po ~1 min).
echo "Sprawdzam backend $SERVER…"
curl -sf -m 90 "$SERVER/health" >/dev/null || { echo "Backend $SERVER nie odpowiada."; exit 1; }

echo "Testy E2E na iPhonie $UDID, backend $SERVER"
cd "$APP_DIR"
LOG=/tmp/subbi-e2e.log
set +e
TEST_RUNNER_SUBBI_E2E_SERVER=$SERVER xcodebuild test -project subbi.xcodeproj -scheme subbi \
  -destination "id=$UDID" -allowProvisioningUpdates -parallel-testing-enabled NO \
  -only-testing:"$ONLY" >"$LOG" 2>&1
STATUS=$?
set -e
grep -E "Test Case .*(passed|failed|skipped)|error:|Test session results" "$LOG" || true
if [[ $STATUS -ne 0 ]] && ! grep -q "Test Case .*started" "$LOG"; then
  echo "Testy nie wystartowały (np. zablokowany telefon). Koniec dziennika ($LOG):"
  tail -15 "$LOG"
fi
[[ $STATUS -eq 0 ]] && echo "** TEST SUCCEEDED **" || echo "** TEST FAILED **"
exit $STATUS
