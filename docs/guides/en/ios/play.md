---
title: Play and come back
system: ios
topic: play
order: 6
minutes: 2
tried: Tried only in a simulator (iPhone and iPad, iOS 27.2) with invented games. Never on a real device.
captures: game, in-game, back
---

## Start
<!-- step play checked beb81a9b:mobile/UITests/OortUITests.swift -->
Tap **Play** on the game page.

![An invented game’s page](../../media/ios/game.en.webp)

## While playing
<!-- step in-game checked beb81a9b:mobile/UITests/OortUITests.swift -->
Starting a game and returning to Oort were checked with an invented game in the simulator. No real game has been tested.

![An invented game](../../media/ios/in-game.en.webp)

## Come back
<!-- step back checked beb81a9b:mobile/UITests/OortUITests.swift beb81a9b:mobile/Sources/OortMobile/SettingsScreens.swift -->
Oort tracks play time on this device. See it in **Settings › Play time**.

![Oort after the game](../../media/ios/back.en.webp)
