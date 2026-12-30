#!/bin/zsh
# Checks the extension in the real Chrome and Opera Air, side by side, with empty profiles and test data. Quit Take It first.
cd "${0:A:h:h}"
mkdir -p build/shots
curl -s -m 1 -o /dev/null -X POST http://127.0.0.1:47615/state && { echo "Quit Take It first, this uses its address."; exit 1; }
[ -d "build/Take It.app" ] || ./build.sh > /dev/null 2>&1
if [ ! -f build/shots/test.mp4 ]; then swiftc -Onone -module-cache-path "${TMPDIR:-/tmp}/takeit-modules" Tools/clip.swift -o build/clip && build/clip build/shots/test.mp4; fi
D=$(mktemp -d "${TMPDIR:-/tmp}/takeit-browser-data.XXXX")
TAKEIT_DATA="$D" "build/Take It.app/Contents/MacOS/TakeIt" >/dev/null 2>&1 & app=$!
trap 'kill $app 2>/dev/null; rm -rf "${D:?}"' EXIT
for n in {1..40}; do curl -s -o /dev/null -X POST http://127.0.0.1:47615/state && break; sleep 0.1; done
node Tools/browser.mjs "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" Chrome > "$D/c.log" 2>&1 & a=$!
node Tools/browser.mjs "/Applications/Opera Air.app/Contents/MacOS/Opera" Opera > "$D/o.log" 2>&1 & b=$!
bad=0; wait $a || bad=1; wait $b || bad=1
cat "$D/c.log" "$D/o.log"; exit $bad
