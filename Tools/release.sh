#!/bin/zsh
# Makes the files for a release in build/release: the app, the extension, and the signed update file. Uploads nothing.
# The update key is in ~/.takeit-signing. Without it, installed apps refuse every later version.
set -e
cd "${0:A:h:h}"
V=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist); S=$(plutil -extract LSMinimumSystemVersion raw Resources/Info.plist)
[ "$(plutil -extract version raw Extension/manifest.json)" = "$V" ] || { echo "Extension/manifest.json must say $V too"; exit 1; }
KEY=${TAKEIT_KEY:-$HOME/.takeit-signing/update.key}; O=build/release
[ -f "$KEY" ] || { echo "No update key at $KEY"; exit 1; }
cp Extension/panel.js docs/panel.js # the web page shows the real panel
./build.sh
rm -rf "${O:?}"; mkdir -p $O
swiftc -module-cache-path "${TMPDIR:-/tmp}/takeit-modules" Tools/sign.swift -o build/sign
grep -qF "$(build/sign key "$KEY")" Sources/Updater.swift || { echo "The app does not know this key"; exit 1; }
ditto -c -k --norsrc --keepParent "build/Take It.app" "$O/Take-It-$V.zip"
# The same file under a name that never changes, for links.
cp "$O/Take-It-$V.zip" $O/Take-It.zip
(cd Extension && zip -qrX "$OLDPWD/$O/Take-It-Extension.zip" . -x '.*')
build/sign write "$KEY" "$O/Take-It-$V.zip" "$V" "$S" $O/update.json
ls -lh $O
