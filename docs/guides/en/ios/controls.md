---
title: Controller and touch
system: ios
topic: controls
order: 7
minutes: 3
tried: Tried only in a simulator (iPhone and iPad, iOS 27.2) with invented games. Never on a real device.
captures: ipad-home, controllers, mapping, controllers
---

## By touch
<!-- step touch checked beb81a9b:mobile/UITests/OortUITests.swift -->
Use touch on iPhone in portrait or landscape, or on iPad. The screens were also tested at the largest text size in the simulator.

![The home screen on iPad](../../media/ios/ipad-home.en.webp)

## With a controller
<!-- step pad checked beb81a9b:mobile/UITests/OortUITests.swift beb81a9b:mobile/Sources/OortMobile/OortNav.swift beb81a9b:mobile/Sources/ShellControllers/PadMapping.swift -->
Pair your controller in iOS **Settings › Bluetooth**. In Oort, A confirms, B goes back, and L or R switches tabs. Never tried with a real controller.

![The Controllers page](../../media/ios/controllers.en.webp)

## Change the buttons
<!-- step map checked beb81a9b:mobile/UITests/OortUITests.swift beb81a9b:mobile/Sources/OortMobile/ControllersScreen.swift -->
For all games, open **Controllers › What each button sends**. For one game, tap **Buttons for this game** on its page. Not tried in a real game.

![The Buttons page](../../media/ios/mapping.en.webp)

## Touch controls in a game
<!-- step onscreen code beb81a9b:mobile/Sources/OortMobile/ControllersScreen.swift https://github.com/sofianbll/oort-nx/releases/tag/ios-v0.1.0-alpha.1 -->
In **Controllers › Touch controls**, choose the size, left stick position, and 2D or 3D mode. Not tried in a real game.

![The Controllers page](../../media/ios/controllers.en.webp)
