#!/bin/zsh
# "fast" uses the app that is already in build. "fast slowly" runs one browser at a time, for a busy Mac.
# Checks the extension in the real Chrome and Opera Air, side by side, with empty profiles and test data. The app may stay open, this uses another address.
cd "${0:A:h:h}"
mkdir -p build/shots
[ "$1" = fast ] || ./build.sh > /dev/null 2>&1
if [ ! -f build/shots/test.mp4 ]; then swiftc -Onone -module-cache-path "${TMPDIR:-/tmp}/takeit-modules" Tools/clip.swift -o build/clip && build/clip build/shots/test.mp4; fi
D=$(mktemp -d "${TMPDIR:-/tmp}/takeit-browser-data.XXXX")
# A copy of the extension that only knows the test address, so nothing reaches the real library.
P=47710; X="$D/ext"; ditto Extension "$X"; sed -i '' "s/^const PORTS = .*/const PORTS = [$P]/" "$X/worker.js"
grep -q "^const PORTS = \[$P\]" "$X/worker.js" || { echo "FAIL  test address"; exit 1; }
export TAKEIT_EXT="$X"
TAKEIT_PORT=$P TAKEIT_DATA="$D" "build/Take It.app/Contents/MacOS/TakeIt" >/dev/null 2>&1 & app=$!
trap 'kill $app 2>/dev/null; rm -rf "${D:?}"' EXIT
for n in {1..40}; do curl -s -o /dev/null -X POST http://127.0.0.1:$P/state && break; sleep 0.1; done
C="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"; O="/Applications/Opera Air.app/Contents/MacOS/Opera"
pids=(); n=0; bad=0
for part in "" renew; do for b in "$C:Chrome" "$O:Opera"; do n=$((n + 1)); node Tools/browser.mjs "${b%:*}" "${b##*:}" $part > "$D/$n.log" 2>&1 & if [ "$2" = slowly ]; then wait $! || bad=1; else pids+=($!); fi; done; done
for p in $pids; do wait $p || bad=1; done
cat "$D"/?.log; exit $bad
