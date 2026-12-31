#!/bin/zsh
# Checks that a real app replaces itself, with throwaway copies that have their own identity, settings and data. Run build.sh first.
# hidden: no window open, so it takes over by itself. quit: a window is open, so it waits for the app to close. bad: a changed download is refused.
cd "${0:A:h:h}"
D=$(mktemp -d "${TMPDIR:-/tmp}/takeit-update.XXXX")
KEY=${TAKEIT_KEY:-$HOME/.takeit-signing/update.key}; M="${TMPDIR:-/tmp}/takeit-modules"
swiftc -module-cache-path $M Tools/sign.swift -o $D/sign & swiftc -module-cache-path $M - -o $D/close <<'S' & wait
import AppKit
for a in NSRunningApplication.runningApplications(withBundleIdentifier: CommandLine.arguments[1]) { a.terminate() }
S
IDS=(hidden quit bad)
trap 'for k in $IDS; do $D/close local.takeit.check.$k; done; sleep 1; for k in $IDS; do defaults delete local.takeit.check.$k; done >/dev/null 2>&1; rm -rf "${D:?}"' EXIT
stamp() { plutil -replace CFBundleIdentifier -string $2 "$1/Contents/Info.plist"; plutil -replace CFBundleShortVersionString -string $3 "$1/Contents/Info.plist"; codesign --force --sign - "$1" 2>/dev/null; }
seen() { plutil -extract CFBundleShortVersionString raw "$D/$1/Take It.app/Contents/Info.plist"; }
up() { curl -s -m 1 -o /dev/null -X POST http://127.0.0.1:$1/state; }
bad=0; ok() { if eval $1; then echo "  ok  $2"; else echo "FAIL  $2"; bad=1; fi }
until_() { for n in {1..80}; do eval $1 && return 0; sleep 0.25; done; return 1 }
n=47720
for k in $IDS; do
  id=local.takeit.check.$k; n=$((n + 1)); w=$D/$k; mkdir -p $w/data $w/web/latest/download $w/web/download/v9.0.0 $w/new
  ditto "build/Take It.app" "$w/Take It.app"; stamp "$w/Take It.app" $id 1.0.0
  ditto "build/Take It.app" "$w/new/Take It.app"; stamp "$w/new/Take It.app" $id 9.0.0
  z=$w/web/download/v9.0.0/Take-It-9.0.0.zip; ditto -c -k --norsrc --keepParent "$w/new/Take It.app" $z
  $D/sign write "$KEY" $z 9.0.0 15.0 $w/web/latest/download/update.json
  [ $k = bad ] && printf x >> $z
  a=(); [ $k = quit ] || a=(--args --quiet)
  open -g -n --env TAKEIT_DATA=$w/data --env TAKEIT_PORT=$n --env TAKEIT_UPDATES=file://$w/web "$w/Take It.app" $a
done
ok 'until_ "[ \$(seen hidden) = 9.0.0 ]"' "with no window open it replaces itself"
ok 'until_ "up 47721"' "and is back in the background"
ok 'until_ "[ -d \"$D/quit/data/Update/Take It.app\" ]"' "with a window open the update is downloaded"
ok '[ $(seen quit) = 1.0.0 ] && up 47722' "and waits"
$D/close local.takeit.check.quit
ok 'until_ "[ \$(seen quit) = 9.0.0 ]"' "closing the app puts it in place"
ok '! up 47722 && codesign --verify --strict "$D/quit/Take It.app"' "it stays closed, and its signature is whole"
ok '[ $(seen bad) = 1.0.0 ] && up 47723 && [ ! -e $D/bad/data/Update ]' "a changed download is refused"
ok '[ -z "$(ls -A $D/hidden | grep "^\.Take")" ]' "nothing is left behind"
[ $bad = 0 ] && echo "ALL GOOD"; exit $bad
