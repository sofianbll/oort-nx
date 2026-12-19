---
title: Add a Switch game to build
system: mac
topic: add-switch
order: 3
minutes: 15
tried: Checked automatically with invented games. No real game started, no real Drive transfer and no real controller with this version.
captures: tools, settings-engine, add-menu, missing:add-review, game-build
---

## What you need
<!-- step needs code 7b5fad9f:PLAYER-GUIDE.md 7b5fad9f:README.fr.md -->
Your own game files, your `prod.keys`, and the right to use them. Oort provides no game, key or firmware. Building also needs Xcode 27.2 or later, the expected Metal compiler and macOS 26.6.

![The build tools; the keys shown are an invented, refused file (picture in French)](../../media/mac/tools.fr.webp)

## Prepare the tools
<!-- step tools code 7b5fad9f:apps/mac/OortMac/Views/Setup/SetupCheckView.swift 7b5fad9f:PLAYER-GUIDE.md -->
**Settings › Switch › Engine › Open Setup** shows what is missing. Each installation asks first and shows where it goes.

![Settings › Switch › Engine](../../media/mac/settings-engine.en.webp)

- install the full Xcode app from the [Mac App Store](https://apps.apple.com/app/xcode/id497799835). Open it for the first time and complete the setup steps it offers
- optional: if **External Agent Access** appears and you do not use external agents, choose **Never**. This [permission](https://developer.apple.com/documentation/xcode/giving-external-agents-access-to-xcode) is independent of Metal
- if **Additional Components** appears on first launch, select **Metal Toolchain**, then **Install**
- otherwise, check **Metal Toolchain** in **Xcode › Settings › Components › Other Components** and choose **Get** if it is missing
- return to Oort’s setup and check that the **Metal compiler** card says **Ready**

The **Xcode** card can say **Ready** while Metal is missing. The **nxnative engine** card is for Oort’s engine, separate from Apple’s tools.

For details, see [Apple’s instructions for Xcode components](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components).

## Choose the files
<!-- step choose code 7b5fad9f:apps/mac/OortMac/Views/AddGame/AddGameView.swift 7b5fad9f:apps/mac/OortMac/Views/AddGame/AddGameRows.swift -->
**Add Game…**, or ⌘N, then your NSP, XCI, NSZ, XCZ or NUP files. They stay where they are.

![The Library menu of the control center](../../media/mac/add-menu.en.webp)

## Review
<!-- step review code 7b5fad9f:apps/mac/OortMac/Views/AddGame/AddGameView.swift 7b5fad9f:PLAYER-GUIDE.md -->
Look at the game, update, DLC, destination and space. **Add to library only** keeps the game for later.

<!-- missing add-review: The Review step with an invented game. -->

## Build
<!-- step build code 7b5fad9f:apps/mac/OortMac/Views/AddGame/AddGameStepThreeView.swift 7b5fad9f:PLAYER-GUIDE.md -->
**Add and port** starts the engine, or joins the queue while another game builds; you can close the screen, it goes on. How long depends on the game and the Mac. No real game was built with this version.

![An invented game, Build button (picture in French)](../../media/mac/game-build.fr.webp)
