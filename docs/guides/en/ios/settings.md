---
title: Essential settings
system: ios
topic: settings
order: 8
version: 0.1.0-alpha.1
minutes: 2
tried: Tried only in a simulator (iPhone and iPad, iOS 27.2) with invented games. Never on a real device.
captures: settings, settings-end, options
---

## The Settings page
<!-- step all checked beb81a9b:mobile/UITests/OortUITests.swift beb81a9b:mobile/Sources/OortMobile/SettingsScreens.swift -->
Add a game, play time, folders, options shared by every game.

![The Settings page](../../media/ios/settings.en.webp)

## Sounds and touch
<!-- step sounds checked beb81a9b:mobile/UITests/OortUITests.swift beb81a9b:mobile/Sources/OortMobile/SettingsScreens.swift -->
**Sounds and touch**: turn **Sounds** or **Vibrations** off, or change the **Sound pack**. Not listened to on a real device.

![The end of Settings](../../media/ios/settings-end.en.webp)

## A game’s options
<!-- step game checked beb81a9b:mobile/UITests/OortUITests.swift beb81a9b:mobile/Sources/OortMobile/GameScreens.swift -->
They come from the game itself, and win over the shared settings.

![A game’s options](../../media/ios/options.en.webp)
