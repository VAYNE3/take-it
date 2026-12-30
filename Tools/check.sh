#!/bin/zsh
# Checks the logic with throwaway data, and draws the screens into build/shots. Never touches the real library.
# The three parts share nothing, so they run side by side.
cd "${0:A:h:h}"
mkdir -p build/shots
swiftc -Onone -j 6 -swift-version 5 -disable-sandbox -parse-as-library -D TOOL -target arm64-apple-macos15.0 -module-cache-path "${TMPDIR:-/tmp}/takeit-modules" \
  Sources/*.swift Tools/check.swift -o build/check 2>&1 | grep -E 'error:' && exit 1
D=$(mktemp -d "${TMPDIR:-/tmp}/takeit-check.XXXX")
trap 'rm -rf "${D:?}"' EXIT
ffmpeg -v error -f lavfi -i testsrc2=size=480x300:rate=15:duration=2 -loop 0 $D/a.webp -pix_fmt yuv420p $D/a.mp4
n=47700; pids=()
for p in files browser board; do
  n=$((n + 1))
  TAKEIT_DATA="$D/$p" TAKEIT_PORT=$n build/check $p $D > "$D/$p.log" 2>&1 &
  pids+=($!)
done
( sleep 90; kill $pids 2>/dev/null ) & guard=$!
bad=0
for k in 1 2 3; do p=${${(s: :):-files browser board}[k]}; wait $pids[k] || bad=1; grep -vE 'xpcservice|reply handler' "$D/$p.log"; done
kill $guard 2>/dev/null
exit $bad
