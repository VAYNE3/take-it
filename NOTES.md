# Take It

Native Mac mood boards in folders, PureRef style, with a browser extension that puts any picture in a folder with one right-click. SwiftUI and AppKit, no dependencies, no Xcode project. English-only UI, silver look modelled on RonDesignLab's Flysight shot (thin two-tone headline, wire plates, ink controls, one tiny lime light).

- `Sources/Library.swift` folders and boards, tidy placement, disk. `Files.swift` pictures saved once by content, decoded at the size on screen. `Ingest.swift` drops and pastes. `Server.swift` listens on 127.0.0.1 for the extension only (its fixed id is checked through Origin).
- `Sources/Canvas.swift` the board: plain layers, no timers. GIFs and clips play only while the window can be seen and not in Low Power Mode.
- `Sources/Shelf.swift`, `BoardScreen.swift`, `App.swift`, `Look.swift` the screens and the style.
- `Sources/Updater.swift` looks for a new version at start and once a day, checks its signature, and swaps the app when no window is open or when it closes.
- `docs/` the web page. Its board and folders work, with the real panel (`docs/panel.js` is a copy that `Tools/release.sh` renews). All pictures on it were drawn by code for it.
- `Extension/` one folder for every browser built like Chrome, and Firefox. Firefox has a different address on every Mac, so the app asks once before it lets it in. `page.js` finds the picture under the pointer, `worker.js` fetches the real file and checks it, `panel.js` is the folder list. The app copies it to `~/Library/Application Support/Take It/Browser Extension`, where the browser loads it. After an update of the app it loads itself again. While working on it, press reload on the browser's extensions page.

Commands: `./build.sh install` puts the only copy in /Applications. `Tools/check.sh` checks the logic and draws the screens. `Tools/browser.sh` checks the extension in the real Chrome and Opera Air with empty profiles, on its own address, so the app may stay open. `node Tools/firefox.mjs <Firefox.app>` does the same in Firefox, with the real right-click menu. `Tools/update.sh` checks that a real app replaces itself. All need to run outside a sandbox.

Releases: raise the version in `Resources/Info.plist` and `Extension/manifest.json`, run the three checks, then `Tools/release.sh`. It leaves four files in `build/release` for a GitHub release tagged `v` and the version: `Take-It-<version>.zip` and `update.json` are what installed apps look for, `Take-It.zip` and `Take-It-Extension.zip` are for people. The update key is `~/.takeit-signing/update.key`, only on this Mac and never in Git. Without it no installed app accepts a new version, so keep a copy somewhere safe.

Data: `~/Library/Application Support/Take It`. Deleted folders stay 30 days (right-click the first screen, Recently deleted).

## Where things stand (1.2.0, 31 December 2026)

- 1.0: folders with subfolders, the board, the extension for Chrome and Opera Air. 1.1: Save all, or Save with a number when pictures are selected (Cmd-S). It asks for a place and makes a folder there with the board's name, holding the original files (crops and black and white are not applied). An existing folder is never touched, the next one gets a number.
- 1.1.1: when a library or board file cannot be read, the pictures it names are no longer cleaned up at the next start.
- 1.2.0: updates itself, one extension for every Chrome-like browser and Firefox, the web page. The app runs on Apple silicon and Intel.
- Checked automatically: storage, folders, board, saving, and the extension in the real Chrome and Opera Air. The real right-click menu was checked in Firefox 162. Not checked: a real click on that menu in Chrome and Opera Air, Pinterest and ArtStation (they refused the automated browser), and the app on a real Intel Mac (that half was started under Rosetta).
- Not in it, compared with PureRef: drawing on the board, click-through windows.
- The code is in the GitHub repository `VAYNE3/take-it`.
- Never clear the library folder. Tests use their own folder (`TAKEIT_DATA`).
