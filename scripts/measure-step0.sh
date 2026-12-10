#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_BIN="$ROOT_DIR/build/TewSpike.app/Contents/MacOS/TewSpike"
WS_PID="$(pgrep -x WindowServer)"

sample_ws() {
  # Sample 2 passes 4s apart; the second pass reports exact CPU% over that 4s interval.
  top -l 2 -s 4 -pid "$WS_PID" -stats pid,cpu 2>/dev/null \
    | awk -v pid="$WS_PID" '$1 == pid { val = $2 } END { print val }'
}

echo "WindowServer PID: $WS_PID"
WS_BASE=$(sample_ws)
echo "BASELINE_NO_APP windowserver_cpu=${WS_BASE}%"

for mode in idle image_swap ca_displaylink ca_native; do
  OUT_FILE="/tmp/tew_bench_${mode}.txt"
  "$APP_BIN" --benchmark --mode="$mode" --duration=6 > "$OUT_FILE" 2>&1 &
  APP_PID=$!
  sleep 1
  WS_CPU=$(sample_ws)
  wait "$APP_PID"
  cat "$OUT_FILE"
  echo "  -> windowserver_cpu=${WS_CPU}% (delta vs baseline)"
done
