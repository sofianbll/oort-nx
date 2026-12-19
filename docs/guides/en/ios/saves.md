---
title: Saves
system: ios
topic: saves
order: 9
minutes: 3
tried: Tried only in a simulator (iPhone and iPad, iOS 27.2) with invented games. Never on a real device.
captures: game-more, settings, game-more
---

## Where they are
<!-- step where code beb81a9b:mobile/Sources/OortMobile/GameScreens.swift -->
In Files, open **On My iPhone** or **On My iPad**, then **Oort NX › games** and the game’s folder. Its saves are all the items whose names start with `save`, including `save` and sometimes `save_device`.

![More of a game’s page](../../media/ios/game-more.en.webp)

## Follow a folder
<!-- step follow code beb81a9b:mobile/Sources/OortMobile/GameScreens.swift beb81a9b:mobile/Sources/ShellHost/CloudSaveSyncCheck.swift -->
On the game page, tap **Follow a folder you choose**, or use **Settings › Data and saves › Folder the saves follow** for all games. Saves stay on the device unless you choose a folder in Files, such as one in iCloud Drive. Sync hasn’t been tested.

![The Settings page](../../media/ios/settings.en.webp)

## Before removing a game
<!-- step copy code beb81a9b:mobile/Sources/OortMobile/Resources/Localizable.xcstrings -->
Tap **Remove from this device**, then choose **Remove the game, keep its saves**. A deleted save cannot come back.

![More of a game’s page](../../media/ios/game-more.en.webp)
