#!/bin/sh
# Measures what sleeping tabs give back: opens local pages, lets all but one sleep, and adds up the memory of the
# app and of its page processes before and after, as Activity Monitor counts it.
#   scripts/memory.sh [tabs]
set -eu
cd "$(dirname "$0")/.."
tabs="${1:-100}"
port=8131
python3 Tools/demo/server.py "$port" & server=$!
before="$(mktemp)"
trap 'kill $server 2>/dev/null; rm -f "$before"' EXIT
pages() { pgrep -f 'com.apple.WebKit.WebContent' | sort || true; }
pages > "$before"
build/Selancar.app/Contents/MacOS/Selancar --pages "http://127.0.0.1:$port" \
  --steps "wait:1; fill:$tabs; wait:12; print; wait:12; idle:maximum; wait:14; quit" &
app=$!
measure() {
  new="$(pages | comm -13 "$before" -)"
  # shellcheck disable=SC2086
  python3 - "$1" "$app" $new <<'PY'
import ctypes, sys
lib = ctypes.CDLL("/usr/lib/libproc.dylib")
def footprint(pid):
    data = (ctypes.c_uint64 * 64)()
    # rusage_info_v4: after 16 bytes of an id, the seventh and eighth numbers are resident size and footprint.
    return data[2 + 7] if lib.proc_pid_rusage(int(pid), 4, ctypes.byref(data)) == 0 else 0
app, *pages = [footprint(p) / 1e6 for p in sys.argv[2:]]
print(f"{sys.argv[1]}: app {app:.0f} MB, {len(pages)} page processes {sum(pages):.0f} MB", flush=True)
PY
}
sleep $((1 + tabs * 8 / 100 + 14))
measure "awake "
sleep 18
measure "asleep"
wait "$app" || true
