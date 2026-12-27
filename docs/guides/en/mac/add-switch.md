---
title: Add a Switch game to build
system: mac
topic: add-switch
order: 3
minutes: 15
tried: Automated checks used invented games. We did not launch a real game, transfer files on Google Drive or use a real controller with this version.
captures: tools, settings-engine, add-menu, missing:add-review, game-build
---

## What you need
<!-- step needs code 7b5fad9f:PLAYER-GUIDE.md 7b5fad9f:README.fr.md -->
Use your own game files with permission and your `prod.keys` if the format requires it. Oort provides no games, keys or firmware. To build, you need nxnative, Xcode 27.2 or later, the expected Metal compiler and macOS 26.6 or later.

![The build tools with a test key file that Oort rejected (picture in French)](../../media/mac/tools.fr.webp)

## Prepare the tools
<!-- step tools code 7b5fad9f:apps/mac/OortMac/Views/Setup/SetupCheckView.swift 7b5fad9f:PLAYER-GUIDE.md -->
In **Settings › Switch › Engine**, choose **Open Setup** to see what is missing. Oort shows the folder and asks before preparing nxnative or downloading the Metal compiler.

![Settings › Switch › Engine](../../media/mac/settings-engine.en.webp)

- install the full Xcode app from the [Mac App Store](https://apps.apple.com/app/xcode/id497799835). Open it for the first time and complete the setup steps it offers
- optional: if **External Agent Access** appears and you do not use external agents, choose **Never**. This [permission](https://developer.apple.com/documentation/xcode/giving-external-agents-access-to-xcode) is independent of Metal
- in Oort’s setup, choose **Install** on the **Metal compiler** card and wait until it says **Ready**

You do not need to install **Metal Toolchain** in Xcode: Oort asks Apple for the version tested with the engine, even if your Xcode already has another one. The **nxnative engine** card is for Oort’s engine, separate from Apple’s tools.

## Choose the files
<!-- step choose code 7b5fad9f:apps/mac/OortMac/Views/AddGame/AddGameView.swift 7b5fad9f:apps/mac/OortMac/Views/AddGame/AddGameRows.swift -->
Open **Add Game** in the control center or press ⌘N, then choose **Choose game files**. Select your NSP, XCI, NSZ or XCZ files, or a single Switch 2 NUP. They stay where they are.

![The Library menu of the control center](../../media/mac/add-menu.en.webp)

## Review
<!-- step review code 7b5fad9f:apps/mac/OortMac/Views/AddGame/AddGameView.swift 7b5fad9f:PLAYER-GUIDE.md -->
Check the update and DLC in the file list. Check the name, destination and any disk space warning before you build. **Add to library only** keeps the game for later.

<!-- missing add-review: The Review step with an invented game. -->

## Build
<!-- step build code 7b5fad9f:apps/mac/OortMac/Views/AddGame/AddGameStepThreeView.swift 7b5fad9f:PLAYER-GUIDE.md -->
Choose **Add and port** to start the build or add the game to the queue. You can return to the library while it builds, and how long it takes depends on the game and your Mac. No real game was built to check this guide.

![An invented game, Build button (picture in French)](../../media/mac/game-build.fr.webp)
