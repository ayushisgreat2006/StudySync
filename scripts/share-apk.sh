#!/usr/bin/env bash
# Optional Linux/macOS/Git-Bash version. The .ps1 is the primary script.
set -euo pipefail

APK="${1:-flutter/build/app/outputs/flutter-apk/app-release.apk}"
PORT="${PORT:-8000}"

if [ ! -f "$APK" ]; then
  echo "APK not found: $APK"
  echo "Build it first: cd flutter && flutter build apk --release --split-per-abi"
  exit 1
fi

mkdir -p share
cp "$APK" share/studysync.apk
echo "APK copied to share/studysync.apk"

if command -v python3 >/dev/null 2>&1; then
  (cd share && python3 -m http.server "$PORT") &
elif command -v python >/dev/null 2>&1; then
  (cd share && python -m http.server "$PORT") &
else
  (cd share && npx --yes serve -l "$PORT" .) &
fi
SERVER_PID=$!

if ! command -v cloudflared >/dev/null 2>&1; then
  echo "cloudflared not found. Install it, then rerun."
  kill "$SERVER_PID" 2>/dev/null || true
  exit 1
fi

cloudflared tunnel --url "http://localhost:$PORT" &
TUNNEL_PID=$!

sleep 8
echo "Look in the cloudflared output above for https://xxxx.trycloudflare.com"
echo "Your link ends with /studysync.apk"
wait "$TUNNEL_PID"
