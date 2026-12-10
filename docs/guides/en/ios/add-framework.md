---
title: Add a game (.framework)
system: ios
topic: add-framework
order: 5
minutes: 3
tried: Tried only in a simulator (iPhone and iPad, iOS 27.2) with invented games. Never on a real device.
captures: empty, picker, import-refused
---

## What you need
<!-- step know code beb81a9b:mobile/Sources/OortMobile/Resources/Localizable.xcstrings beb81a9b:mobile/Sources/OortMobile/FrameworkImport.swift -->
Choose a `DmGame….framework` folder signed with the same certificate as Oort. The app’s signature must allow it to load that folder. Oort for Mac cannot prepare games for iPhone or iPad yet, and no real game was tried.

![The app with no game](../../media/ios/empty.en.webp)

## Choose the folder
<!-- step pick checked beb81a9b:mobile/UITests/OortUITests.swift beb81a9b:mobile/Sources/OortMobile/FrameworkImport.swift -->
Tap **Add a game**, then choose the folder in Files. Oort copies it into its own folder and leaves the original in place.

![Apple’s Files](../../media/ios/picker.en.webp)

## If Oort refuses
<!-- step refused checked beb81a9b:mobile/UITests/OortUITests.swift -->
Read the message to find out why the import failed. It may report an invalid folder, symbolic links, insufficient space, an incompatible signature or a failed copy. Tap **OK**.

![The error message for a folder Oort could not import](../../media/ios/import-refused.en.webp)
