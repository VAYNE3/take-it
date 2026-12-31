<p align="center"><a href="https://vayne3.github.io/take-it/"><img src="docs/card.jpg" alt="Take It: see a picture, take it" width="100%"></a></p>

<h3 align="center"><a href="https://vayne3.github.io/take-it/">Try it on the web page</a> &nbsp;·&nbsp; <a href="https://github.com/VAYNE3/take-it/releases/latest/download/Take-It.zip">Download for Mac</a> &nbsp;·&nbsp; <a href="https://github.com/VAYNE3/take-it/releases/latest/download/Take-It-Extension.zip">Browser extension</a></h3>

Take It is a mood board app for Mac. Right-click any picture in your browser and it lands in a folder. Open the folder and it is a board.

It is free and needs macOS 15 or later.

![Folders](docs/shelf.webp)

## What it does

- **One click from the browser.** Right-click, pick a folder, done. It fetches the largest version the site keeps, and works on covered pictures, backgrounds and clips too.
- **Folders in folders.** Make them in the app or straight from the right-click panel. Deleted ones can come back for 30 days.
- **A real board.** Move, turn, crop, flip, black and white, colour picker, notes. Arrange puts everything back in rows. GIFs and short clips play.
- **Get everything out again.** Save a whole board, or only what you selected, as the original files.
- **Light.** A still board uses no processor time. No account, no cloud, no tracking.
- **Updates itself.** New versions come by themselves and must carry the right signature before they open. Turn it off in the Take It menu.

![A board](docs/board.webp)

## Install

1. [Download Take It](https://github.com/VAYNE3/take-it/releases/latest/download/Take-It.zip) and move it to your Applications folder.
2. Open it. The first time, macOS says it cannot check the app, because it is not registered with Apple. Press Done.
3. Go to System Settings, Privacy & Security, scroll down and press Open Anyway.

## Browsers

The extension comes inside the app: press **Connect browser**. Or [download it](https://github.com/VAYNE3/take-it/releases/latest/download/Take-It-Extension.zip) and unzip it.

| Browser | How |
| --- | --- |
| Chrome, Opera, Opera Air, Edge, Brave, Arc, Vivaldi and others built like Chrome | Open `chrome://extensions`, turn on Developer mode, drag the folder in |
| Firefox | Open `about:debugging#/runtime/this-firefox`, press Load Temporary Add-on, choose `manifest.json`. Firefox forgets it when it quits |
| Safari | No extension. Drag pictures into the app, or copy and paste them |

In Opera, also open Details on the Take It card and allow access to search results, so Google Images works.

## Privacy

Your pictures stay in `~/Library/Application Support/Take It`. The extension talks only to the app, on your own Mac. The app itself goes online for one thing: once a day it asks GitHub whether there is a new version.

## Build it yourself

You need Xcode. There are no other dependencies.

```bash
./build.sh install
```

[NOTES.md](NOTES.md) explains how the code is laid out and how to run the checks.
