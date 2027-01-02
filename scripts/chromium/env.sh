# Shared settings for the Chromium scripts. Source it, do not run it.
# Everything big lives outside this repository, in one folder that can be deleted as a whole.
repo="$(cd "$(dirname "$0")/../.." && pwd)"
# Exported, because HOME is another one below and the scripts that are started from here have to find the same place.
export CHROMIUM_ROOT="$("$repo/scripts/chromium/root.sh")"
CHROMIUM_VERSION="${CHROMIUM_VERSION:-$(cat "$repo/chromium/VERSION")}"
src="$CHROMIUM_ROOT/src"
logs="$CHROMIUM_ROOT/logs"

# Free space to keep, in MB. The system disk also holds the swap files, which grow 1 GB at a time when
# memory runs short. So a long command first pauses, continues when the space is back, and stops only
# when that does not help.
MIN_FREE_WORK="${MIN_FREE_WORK:-16000}"
MIN_FREE_SYSTEM="${MIN_FREE_SYSTEM:-6500}"
PAUSE_BELOW="${PAUSE_BELOW:-7300}"
CONTINUE_ABOVE="${CONTINUE_ABOVE:-7800}"
LONGEST_PAUSE="${LONGEST_PAUSE:-2700}"  # seconds
# With more swap in use than this, a build goes on with fewer compilers.
MOST_SWAP="${MOST_SWAP:-9500}"

if [ ! -d "$(dirname "$CHROMIUM_ROOT")" ]; then
  echo "error: $(dirname "$CHROMIUM_ROOT") does not exist. Is the drive connected? Set CHROMIUM_ROOT to use another place." >&2
  exit 1
fi
mkdir -p "$CHROMIUM_ROOT/home" "$CHROMIUM_ROOT/tmp" "$logs"

# Signing needs the home of the person: Apple's profile lies there, and macOS reads it only with their keychains.
export NUA_OWN_HOME="${NUA_OWN_HOME:-$HOME}"

# The tools write caches into HOME (cipd, vpython, siso, gsutil). This one is on the work drive, and
# it also keeps the person's own git name and email out of every request.
export HOME="$CHROMIUM_ROOT/home"
export TMPDIR="$CHROMIUM_ROOT/tmp"
export XDG_CACHE_HOME="$HOME/.cache" XDG_CONFIG_HOME="$HOME/.config"
export VPYTHON_VIRTUALENV_ROOT="$HOME/.vpython-root"
export CIPD_CACHE_DIR="$HOME/.cipd-cache"
export PYTHONPYCACHEPREFIX="$HOME/.pycache"
# No usage reports, and no surprise updates of the tools in the middle of a build.
export DEPOT_TOOLS_METRICS=0 DEPOT_TOOLS_COLLECT_METRICS=0 DEPOT_TOOLS_REPORT_BUILD=0
export DEPOT_TOOLS_UPDATE=0
export GIT_TERMINAL_PROMPT=0
export PATH="$CHROMIUM_ROOT/depot_tools:/usr/bin:/bin:/usr/sbin:/sbin"

# Projects inside the source with a git of their own. Their patches are in a folder with their name.
inside=(third_party/ffmpeg)

# Which code an engine was built from. "wanted" is what this repository says, "held" is what lies in the source now.
# patch.sh writes down which two belong together, build.sh which "held" it built, and fit.sh compares them.
pairs="$CHROMIUM_ROOT/put-in"
wanted_code() {
  (cd "$repo/chromium" && find VERSION args patches nua -type f ! -name .DS_Store -print0 | LC_ALL=C sort -z |
    xargs -0 shasum -a 256 | shasum -a 256 | cut -d' ' -f1)
}
held_code() {
  local project
  (cd "$src" && {
    cat chrome/VERSION "$repo/chromium/args/common.gn"
    for project in . "${inside[@]}"; do
      [ ! -e "$project/.git" ] || git -C "$project" diff --ignore-submodules=all --no-ext-diff --no-color --full-index
    done
    # A checkout from before the new name puts our code into another folder. While that is there, it is what counts, so
    # both see the same.
    ours=nua; [ ! -d selancar ] || ours=selancar
    [ ! -d "$ours" ] || find "$ours" -type f ! -name .DS_Store -print0 | LC_ALL=C sort -z | xargs -0 shasum -a 256
  } | shasum -a 256 | cut -d' ' -f1)
}
belong_together() { # <wanted> <held>
  { grep -vx "$1 $2" "$pairs" 2>/dev/null | tail -50 || true; echo "$1 $2"; } >"$pairs.new.$$"
  mv "$pairs.new.$$" "$pairs"
}
# Whether something builds in this source, also when it was started by hand.
is_building() {
  local one
  one="$(cat "$CHROMIUM_ROOT/building" 2>/dev/null || true)"
  if [ -n "$one" ] && [ "$one" != $$ ] && kill -0 "$one" 2>/dev/null; then return 0; fi
  # Only one that works in this folder: there may be another Chromium on this Mac.
  for one in $(pgrep -x siso); do
    case "$(lsof -a -p "$one" -d cwd -Fn 2>/dev/null)" in *"n$src"*) return 0 ;; esac
  done
  return 1
}

free_mb() { df -m "$1" | awk 'NR==2 {print $4}'; }

# check_space [MB the system disk needs]
check_space() {
  work="$(free_mb "$CHROMIUM_ROOT")"; system="$(free_mb /System/Volumes/Data)"; needed="${1:-$MIN_FREE_SYSTEM}"
  if [ "$work" -lt "$MIN_FREE_WORK" ] || [ "$system" -lt "$needed" ]; then
    echo "error: too little space: $work MB on the work drive (needs $MIN_FREE_WORK), $system MB on the system disk (needs $needed)." >&2
    return 1
  fi
}

note() {
  printf '%s work %sMB system %sMB %s load%s %s\n' "$(date '+%F %T')" "$(free_mb "$CHROMIUM_ROOT")" \
    "$(free_mb /System/Volumes/Data)" "$(sysctl -n vm.swapusage | awk '{print "swap " $6}')" \
    "$(sysctl -n vm.loadavg | awk '{print " " $2}')" "${1:-}" >>"$logs/machine.log"
}

# end_group <process group>: asks it to stop, which keeps what is done, and makes sure that it does. On a Mac without free
# memory one that was only asked once went on for more than a minute and nearly filled the disk.
end_group() {
  kill -INT -"$1" 2>/dev/null; kill -CONT -"$1" 2>/dev/null
  for second in $(seq 1 "${END_WAIT:-30}"); do kill -0 -"$1" 2>/dev/null || return 0; sleep 1; done
  note "asked again to stop"
  kill -INT -"$1" 2>/dev/null
  for second in $(seq 1 "${END_WAIT:-30}"); do kill -0 -"$1" 2>/dev/null || return 0; sleep 1; done
  note "ended by force"
  kill -KILL -"$1" 2>/dev/null
}

# watch_space <process group>: looks every 10 seconds, writes a line every minute.
watch_space() {
  paused=0; turn=0
  while kill -0 "$1" 2>/dev/null; do
    [ $((turn % 6)) -ne 0 ] || note
    turn=$((turn + 1))
    system="$(free_mb /System/Volumes/Data)"
    if ! kill -0 $$ 2>/dev/null; then
      # The script itself was stopped from outside. The compilers must not go on without a guard.
      note "stopped with the script"
      end_group "$1"
      break
    elif ! check_space || [ $paused -gt "$LONGEST_PAUSE" ]; then
      note stopped; echo space >"$logs/stopped-by-guard"
      echo "Stopped: running again continues from here." >&2
      end_group "$1"
      break
    elif [ -n "${CAN_LOWER_JOBS:-}" ] && [ "$(sysctl -n vm.swapusage | awk '{print int($6)}')" -gt "$MOST_SWAP" ]; then
      note "stopped to go on with fewer compilers"; echo swap >"$logs/stopped-by-guard"
      end_group "$1"
      break
    elif [ $paused -eq 0 ] && [ "$system" -lt "$PAUSE_BELOW" ]; then
      note paused; kill -STOP -"$1" 2>/dev/null; paused=1
    elif [ $paused -gt 0 ] && [ "$system" -gt "$CONTINUE_ABOVE" ]; then
      kill -CONT -"$1" 2>/dev/null; note "continued after ${paused}s"; paused=0
    elif [ $paused -gt 0 ]; then
      paused=$((paused + 10))
    fi
    sleep 10
  done
}

# guarded <command...>: runs at low priority, keeps the Mac awake, and watches space and memory.
guarded() {
  check_space "$CONTINUE_ABOVE"
  # Its own process group, so that pausing and stopping reach every compiler it started.
  /usr/bin/perl -e 'setpgrp(0, 0); exec @ARGV or die' caffeinate -i nice -n 15 taskpolicy -c utility "$@" &
  job=$!
  # Its own process group too, so that it outlives a stop of the script and can end the compilers.
  set -m; watch_space $job & watcher=$!; set +m
  trap 'kill -INT -$job 2>/dev/null; kill -CONT -$job 2>/dev/null; kill $watcher 2>/dev/null; exit 130' INT TERM
  code=0; wait $job || code=$?
  # With its whole group, or this waits until its last sleep is over.
  kill -- -$watcher 2>/dev/null || true
  wait $watcher 2>/dev/null || true
  trap - INT TERM
  return $code
}

# Makes Apple's Metal compiler available from the saved disk image. Prints the folder with the tools.
metal_tools() {
  tools="${METAL_TOOLS:-/Volumes/MetalToolchainCryptex/Metal.xctoolchain/usr/bin}"
  [ -x "$tools/metal" ] || diskutil image attach --readOnly --mountOptions nobrowse \
    "$(ls "$CHROMIUM_ROOT"/metal-download/*/Restore/*.dmg | head -1)" >/dev/null
  [ -x "$tools/metal" ] || { echo "error: the Metal compiler is missing. Run scripts/chromium/fetch.sh." >&2; return 1; }
  echo "$tools"
}
