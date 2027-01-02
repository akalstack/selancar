#!/bin/sh
# Uses the built app to check its web engine: loading, history, typing, resizing, tabs, page control
# and crash recovery. Takes a few minutes; with "--parts input,crash" only those.
#   scripts/check-engine.sh <name> [extra app arguments, such as --webkit]
# APP chooses another app, such as build/chromium-arm64/Nua.app. Results go to build/check/<name>.json.
# ENGINE_ARCH=x86_64 runs the Intel half through Rosetta.
set -eu
cd "$(dirname "$0")/.."
name="${1:-engine}"; [ $# -gt 0 ] && shift
mkdir -p build/check
# Without --parts everything is tried in our own engine. The runner shares the parts between several starts side by side.
case " $name $* " in *" --parts "* | *" --webkit "* | " language "*) ;; *) exec python3 -B scripts/testing/run.py --only engine ;; esac
# The runner gives a folder that it takes away itself, also when this script is killed. mktemp would not use TMPDIR.
place="${CHECK_FOLDER:-${TMPDIR:-/tmp}}"; place="${place%/}"
python3 Tools/demo/server.py ${CHECK_PORT:-8126} & server=$!
profile="$(mktemp -d "$place/p.XXXXXX")"
# A home of its own, with a made-up helper program in it for extensions, as apps put theirs there for Chrome.
home="$(mktemp -d "$place/h.XXXXXX")"
# The app too: its processes all have the folder of their profile in their words. And the failures once more, at the end.
end() {
  code=$?
  trap - EXIT INT TERM
  kill $server ${vault:-} ${locked:-} ${proxy:-} ${pretend:-} ${other:-} 2>/dev/null || true
  pkill -f -- "--user-data-dir=$profile" 2>/dev/null || true
  [ -z "${again:-}" ] || pkill -f -- "$again" 2>/dev/null || true
  rm -rf "$profile" "$home"
  [ "$code" = 0 ] || echo "The check $name did not pass. See build/check/$name.log and what begins with FAILED above."
  exit "$code"
}
trap end EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
Tools/demo/helper.py --install "$home"
# A made-up Chrome to import from. The real one is never opened.
python3 Tools/demo/browsers.py "$home/library" > /dev/null
set -- --browsers "$home/library" "$@"
# Stands in for the program of Apple Passwords. The real one is never started here.
cp Tools/demo/apple_helper.py "$home/"
cat > "$home/apple.json" <<'END'
{"logins": [
  {"name": "ann", "password": "apple-made-up-secret", "sites": ["tides.localhost"], "code": "123456"},
  {"name": "ben", "password": "other-made-up-secret", "sites": ["deep.sign.tides.localhost", "tides.example"]},
  {"name": "eve", "password": "third-made-up-secret", "sites": ["www.tides.localhost"]}
]}
END
# uBlock Origin Lite, unpacked. Left out when it is not there.
blocker="${AD_BLOCKER:-$(scripts/chromium/root.sh)/extensions/ubol}"
[ -d "$blocker" ] && set -- --ad-blocker "$blocker" "$@"
# Made-up extensions with panels, one that controls pages and one that groups tabs.
python3 -B Tools/demo/extensions.py "$home/extensions"
set -- --window-extensions "$home/extensions" "$@"
# Bitwarden, unpacked, with a made-up server and vault. The real servers are never reached.
bitwarden="${BITWARDEN:-$(scripts/chromium/root.sh)/extensions/bitwarden}"
names=""; vault=""; trusted=""
case " $* " in *bitwarden*) if [ -d "$bitwarden" ]; then
  python3 -B Tools/demo/vault.py $((${CHECK_PORT:-8126} + 7)) "$home" & vault=$!
  while [ ! -s "$home/vault.key" ]; do kill -0 $vault; sleep 0.2; done
  names=",MAP *.bitwarden.com 127.0.0.1,MAP *.bitwarden.net 127.0.0.1,MAP bitwarden.com 127.0.0.1"
  set -- --bitwarden "$bitwarden" --vault "https://localhost:$((${CHECK_PORT:-8126} + 7))" --vault-log "$home/vault.log" \
    "$@"
  trusted="$(cat "$home/vault.key"),"
fi ;; esac
# Chromium stops drawing a window that others cover, which happens to a check behind a locked screen.
set -- --disable-backgrounding-occluded-windows "$@"
# Nobody has to hear the songs of a check. Captions have to, so for them the sound is real and goes to no speaker.
case " $* " in *words*) set -- --disable-audio-output "$@" ;; *) set -- --mute-audio "$@" ;; esac
# Pretend devices, so the real camera and microphone are never used.
set -- --use-fake-device-for-media-stream=device-count=2 "$@"
# The call of that page is with itself. It has no name on the network, which macOS would have to allow.
case " $* " in *codecs*) set -- --disable-features=WebRtcHideLocalIpsWithMdns --allow-loopback-in-peer-connection "$@" ;; esac
# A pretend AI, for tasks that meet a test for people.
case " $* " in *solve* | *several* | *picture* | *drafts* | *sending* | *shops* | *cards* | *tasks* | *outside* | *replay* | *claude* | *signin* | *language*)
  # By a name, because AI asks before it opens an address on this Mac.
  CLUB="https://shop.example:$((${CHECK_PORT:-8126} + 12))" PAGES="http://closed.example:${CHECK_PORT:-8126}" python3 -B Tools/demo/pretend_ai.py $((${CHECK_PORT:-8126} + 20)) > /dev/null & pretend=$!
  set -- --ai-api "http://127.0.0.1:$((${CHECK_PORT:-8126} + 20))/v1" "$@" ;;
esac
# Real clicks and offers of pages are for AI. It has to be on, and is asked nothing.
case " $* " in *hands* | *offers* | *replay*) set -- --ai "$@" ;; esac
# Another AI app that works in Nua. It stands beside it, because one that Nua starts itself gets nothing.
case " $* " in *outside*)
  python3 -B Tools/demo/other_app.py "$home" "http://shop.example:${CHECK_PORT:-8126}" & other=$!
  set -- --other-app "$home" "$@" ;;
esac
# The real Claude Code with a pretend model and an empty home. It is started beside Nua, as from a terminal.
# macOS keeps it away from the person's own settings and from the Keychain.
case " $* " in *claude*)
  if [ -x "$HOME/.local/bin/claude" ]; then
    mkdir -p "$home/.local/bin"
    cat > "$home/.local/bin/claude" <<END
#!/bin/sh
exec /usr/bin/sandbox-exec -p '(version 1)(allow default)(deny process-exec* (literal "/usr/bin/security"))(deny file-read* file-write* (subpath "$HOME/Library") (subpath "$HOME/.claude") (prefix "$HOME/.claude.json"))' "$HOME/.local/bin/claude" "\$@"
END
    chmod +x "$home/.local/bin/claude"
  fi
  python3 -B Tools/demo/pretend_claude.py "$home" $((${CHECK_PORT:-8126} + 21)) "http://shop.example:${CHECK_PORT:-8126}" & other=$!
  set -- --other-app "$home" "$@"
  # Nua looks for programs there, and has to find the one behind the wall.
  export HOME="$home" ;;
esac
# Another language than English: "id", or a made-up one, "eo", with every text longer and with other letters.
case " $* " in *language*)
  mkdir "$home/languages"
  cp Languages/*.json "$home/languages/"
  python3 -B scripts/languages.py --pretend "$home/languages/eo.json"
  set -- --languages "$home/languages" -AppleLanguages "(${CHECK_LANGUAGE:-eo})" "$@" ;;
esac
# A receiver of Google Cast from the source of Chromium, on a network that only this Mac has, at a known address because macOS
# would have to allow a search. Chromium believes its certificate.
# scripts/chromium/build.sh arm64 third_party/openscreen/src/cast/standalone_receiver:cast_receiver makes it.
case " $* " in *" cast "*)
  receiver="${CAST_RECEIVER:-$(scripts/chromium/root.sh)/src/out/arm64/cast_receiver}"
  (cd "$home" && "$receiver" -g > /dev/null 2>&1) || true
  "$receiver" -v -x -p "$home/generated_root_cast_receiver.key" -d "$home/generated_root_cast_receiver.crt" \
    "${CAST_INTERFACE:-bridge100}" > "build/check/cast-receiver.log" 2>&1 & other=$!
  address="$(ifconfig "${CAST_INTERFACE:-bridge100}" | awk '$1 == "inet" { print $2; exit }')"
  set -- "--media-router-cast-device-ips=$address:8010" "--cast-developer-certificate-path=$home/generated_root_cast_receiver.crt" --cast-log "$PWD/build/check/cast-receiver.log" "$@" ;;
esac
# A pretend key for passkeys can only be plugged in through Chromium's tools, and only they find the buttons of a warning.
case " $* " in *passkeys* | *warnings* | *relaunch*) set -- --remote-debugging-port=0 "$@" ;; esac
# A site whose certificate nobody vouches for, and two that the list of dangerous sites would have.
port="${CHECK_PORT:-8126}"
python3 -B Tools/demo/locked.py $((port + 2)) "$home" & locked=$!
while [ ! -s "$home/trusted.key" ]; do kill -0 $locked; sleep 0.1; done
set -- "--ignore-certificate-errors-spki-list=$trusted$(cat "$home/trusted.key")" --trusted "https://shop.example:$((port + 12))/" --locked "https://locked.example:$((port + 2))/" "--mark_as_phishing=http://trap.example:$port/page/1" \
  "--mark_as_malware=http://harm.example:$port/page/1" "$@"
# A made-up proxy, and Chromium's own log of what it asked the network for.
case " $name $* " in *proxy* | *" --webkit "*)
  python3 -B Tools/demo/proxy.py $((port + 3)) "$port" "$home/proxy.log" & proxy=$!
  case " $* " in *" --webkit "*) ;; *) set -- "--log-net-log=$home/net.json" "$@" ;; esac
  set -- --proxy $((port + 3)) --proxy-log "$home/proxy.log" "$@" ;;
esac
# Made-up sites, for what depends on the name of one. "insecure.example" is not on this Mac, so it counts as plain http.
# The makers of tests for people are made up here too, so nothing ever reaches the real ones.
names="$names,MAP www.google.com 127.0.0.1,MAP *.hcaptcha.com 127.0.0.1,MAP challenges.cloudflare.com 127.0.0.1,MAP *.arkoselabs.com 127.0.0.1"
# YouTube asks there whether a browser is real, and gives a video no more than its first half minute without an answer.
case " $* " in *youtube*) names="" ;; esac
set -- "--host-resolver-rules=MAP *.example 127.0.0.1$names" "$@"
# None of an earlier run.
rm -f "build/check/$name.json"
CFFIXED_USER_HOME="$home" arch -"${ENGINE_ARCH:-arm64}" "${APP:-build/Nua.app}"/Contents/MacOS/Selancar --check-engine "build/check/$name.json" \
  --pages http://127.0.0.1:${CHECK_PORT:-8126} --user-data-dir="$profile" --tab-extension "$PWD/Tools/demo/extension" --panel-extension "$PWD/Tools/demo/panel-extension" \
  --apple-helper "$home/apple_helper.py" --apple-state "$home/apple.json" "$@" 2>"build/check/$name.log"
# This part ends the app, which has to start again by itself. It opens again as a test copy does, empty, and is then no
# program of this script.
case " $* " in *relaunch*)
  again="$(cd "${APP:-build/Nua.app}" && pwd -P)/Contents/MacOS/Selancar --scratch --hands-off\$"
  wait_for=30
  until pgrep -f -- "$again" > /dev/null; do
    [ $wait_for -gt 0 ] || { echo "FAILED   Nua comes back after Chromium's Relaunch"; exit 1; }
    sleep 1; wait_for=$((wait_for - 1))
  done
  # One that starts and ends at once does not count.
  sleep 5
  pgrep -f -- "$again" > /dev/null || { echo "FAILED   Nua stays after Chromium's Relaunch"; exit 1; }
  echo "ok       Nua comes back after Chromium's Relaunch"
  pkill -f -- "$again" || true ;;
esac
[ -s "build/check/$name.json" ] || { echo "no report"; exit 1; }
# Every password of the check ends like this. None may be in what the app or Chromium writes down.
if grep -q -- "-made-up-secret" "build/check/$name.log" "build/check/$name.json"; then
  echo "a password is in the log or the report"
  exit 1
fi
# After the pages without a proxy, no name of theirs may be looked up here.
if [ -s "$home/net.json" ]; then
  python3 Tools/demo/leaks.py "$home/net.json" one.sea.test
  python3 Tools/demo/leaks.py "$home/net.json" two.sea.test
  # From before the proxy, so this one has to be there. Otherwise the two above prove nothing.
  if python3 Tools/demo/leaks.py "$home/net.json" first.sea.test > /dev/null; then echo "the log shows no lookups"; exit 1; fi
fi
# What Chromium takes for impossible. It goes on after most of these, and people would never hear of it.
if grep "Check failed" "build/check/$name.log"; then exit 1; fi
# Swift only warns when code of the main thread runs elsewhere.
if grep "data race detected" "build/check/$name.log"; then exit 1; fi
! grep -q '"isFine" : false' "build/check/$name.json"
