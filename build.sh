#!/bin/zsh
# Builds build/Take It.app for Apple silicon and Intel. "./build.sh install" puts it in /Applications instead, so only one copy exists.
set -e
setopt pipefail
cd "${0:A:h}"
T=$(mktemp -d "${TMPDIR:-/tmp}/takeit.XXXX")
trap 'rm -rf "${T:?}"' EXIT
A="$T/Take It.app/Contents"
pids=()
mkdir -p "$A/MacOS" "$A/Resources" build
FLAGS=(-O -swift-version 5 -disable-sandbox -module-cache-path "${TMPDIR:-/tmp}/takeit-modules")
for c in arm64 x86_64; do swiftc $FLAGS -target $c-apple-macos15.0 -whole-module-optimization -parse-as-library Sources/*.swift -o "$T/$c" & pids+=($!); done
for p in $pids; do wait $p; done
lipo -create "$T/arm64" "$T/x86_64" -output "$A/MacOS/TakeIt"
strip -x "$A/MacOS/TakeIt"
if [ ! -f Resources/TakeIt.icns ]; then
  swiftc $FLAGS Tools/icon.swift -o "$T/icon"
  "$T/icon" Resources/TakeIt.icns Extension/icons
fi
cp Resources/Info.plist "$A/"
cp Resources/TakeIt.icns "$A/Resources/"
cp -R Extension "$A/Resources/Extension"
xattr -cr "$T/Take It.app"
codesign --force --sign - "$T/Take It.app"
DEST=build
[ "$1" = install ] && DEST=/Applications
rm -rf "${DEST:?}/Take It.app"
ditto "$T/Take It.app" "$DEST/Take It.app"
# Only one copy stays on this Mac.
[ "$1" = install ] && rm -rf "build/Take It.app"
echo "Built $DEST/Take It.app"
