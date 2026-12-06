---
title: Add a game (.framework)
system: ios
topic: add-framework
order: 5
version: 0.1.0-alpha.1
minutes: 3
tried: Tried only in a simulator (iPhone and iPad, iOS 27.2) with invented games. Never on a real device.
captures: empty, picker, import-refused
---

## What it takes
<!-- step know code beb81a9b:mobile/Sources/OortMobile/Resources/Localizable.xcstrings beb81a9b:mobile/Sources/OortMobile/FrameworkImport.swift -->
A `DmGame….framework` folder, signed with the same account as the app. Oort for Mac cannot make one yet, and no real game was tried.

![The app with no game](../../media/ios/empty.en.webp)

## Choose the folder
<!-- step pick checked beb81a9b:mobile/UITests/OortUITests.swift beb81a9b:mobile/Sources/OortMobile/FrameworkImport.swift -->
**Add a game**, then the folder in Files. Oort copies it and leaves the original.

![Apple’s Files](../../media/ios/picker.en.webp)

## If Oort refuses
<!-- step refused checked beb81a9b:mobile/UITests/OortUITests.swift -->
Read the message: it is not a game, it has links to files outside its folder, there is not enough space, the signature differs, or the copy failed. Tap **OK**. Nothing has changed.

![The refused-folder message](../../media/ios/import-refused.en.webp)
