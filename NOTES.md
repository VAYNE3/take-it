# Take It

Native Mac mood boards in folders, PureRef style, with a browser extension that puts any picture in a folder with one right-click. SwiftUI and AppKit, no dependencies, no Xcode project. English-only UI, silver look modelled on RonDesignLab's Flysight shot (thin two-tone headline, wire plates, ink controls, one tiny lime light).

- `Sources/Library.swift` folders and boards, tidy placement, disk. `Files.swift` pictures saved once by content, decoded at the size on screen. `Ingest.swift` drops and pastes. `Server.swift` listens on 127.0.0.1 for the extension only (its fixed id is checked through Origin).
- `Sources/Canvas.swift` the board: plain layers, no timers. GIFs and clips play only while the window can be seen and not in Low Power Mode.
- `Sources/Shelf.swift`, `BoardScreen.swift`, `App.swift`, `Look.swift` the screens and the style.
- `Extension/` one folder for Chrome and Opera Air. `page.js` finds the picture under the pointer, `worker.js` fetches the real file and checks it, `panel.js` is the folder list. The app copies it to `~/Library/Application Support/Take It/Browser Extension`, where the browser loads it. After changing it, press reload on the browser's extensions page.

Commands: `./build.sh install` puts the only copy in /Applications. `Tools/check.sh` checks the logic and draws the screens. `Tools/browser.sh` checks the extension in the real Chrome and Opera Air with empty profiles (quit Take It first). Both need to run outside a sandbox.

Data: `~/Library/Application Support/Take It`. Deleted folders stay 30 days (right-click the first screen, Recently deleted).

## Where things stand (1.1.1, 31 December 2026)

- 1.0: folders with subfolders, the board, the extension for Chrome and Opera Air. 1.1: Save all, or Save with a number when pictures are selected (Cmd-S). It asks for a place and makes a folder there with the board's name, holding the original files (crops and black and white are not applied). An existing folder is never touched, the next one gets a number.
- 1.1.1: when a library or board file cannot be read, the pictures it names are no longer cleaned up at the next start.
- Checked automatically: storage, folders, board, saving, and the extension in the real Chrome and Opera Air. Not checked: a real click on the browser's own right-click menu, Pinterest and ArtStation (they refused the automated browser).
- Not in it, compared with PureRef: drawing on the board, click-through windows.
- The code is in the private GitHub repository `VAYNE3/take-it` since 31 December 2026.
- The user's own pictures are in the library now. Never clear it. Tests use their own folder (`TAKEIT_DATA`).
