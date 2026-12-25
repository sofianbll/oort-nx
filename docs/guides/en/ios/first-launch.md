---
title: First launch
system: ios
topic: first-launch
order: 4
minutes: 2
tried: Tried only in a simulator (iPhone and iPad, iOS 27.2) with invented games. Never on a real device.
captures: empty, home-swiped, library
---

## An empty library
<!-- step empty checked beb81a9b:mobile/UITests/OortUITests.swift beb81a9b:mobile/Sources/OortMobile/Resources/Localizable.xcstrings -->
The app shows an empty library message. **Add a game** opens Files.

![The app with no game](../../media/ios/empty.en.webp)

## Home
<!-- step home checked beb81a9b:mobile/UITests/OortUITests.swift -->
Swipe the large picture to switch games. You can also open the selected game’s page and options or tap **Play**.

![The home screen, another invented game](../../media/ios/home-swiped.en.webp)

## The library
<!-- step tabs checked beb81a9b:mobile/UITests/OortUITests.swift beb81a9b:mobile/Sources/OortMobile/LibraryView.swift -->
Search for a game by name. In **Sort**, choose **Last played** or **Name**. Tap **+** to add a game.

![The library with invented games](../../media/ios/library.en.webp)
