---
title: Troubleshooting
system: ios
topic: troubleshooting
order: 12
version: 0.1.0-alpha.1
minutes: 3
tried: Tried only in a simulator (iPhone and iPad, iOS 27.2) with invented games. Never on a real device.
captures: settings-end, code-refused, damaged, settings-end
---

## The app no longer opens
<!-- step expired code beb81a9b:mobile/Sources/OortMobile/SettingsScreens.swift beb81a9b:mobile/Sources/ShellHost/ProvisioningProfile.swift -->
Its signature has probably expired; before that, a banner at the top of **Settings** warns you. Refresh Oort NX in SideStore, or the tool that signed it, with the same account: **How to refresh** shows how. Your games and saves should stay; not tried.

![The end of Settings](../../media/ios/settings-end.en.webp)

## The game’s code is refused
<!-- step code checked beb81a9b:mobile/UITests/OortUITests.swift -->
Oort says **This game's code could not be loaded. Add the game again from its .framework folder.** It is not signed like the app, or it is damaged.

![The refused-code message](../../media/ios/code-refused.en.webp)

## A game has an exclamation mark
<!-- step damaged checked beb81a9b:mobile/UITests/OortUITests.swift -->
Tap **See the problem** on the game. Its page says what is missing, under **If something is wrong**. Then tap **Add it again** and choose the .framework folder.

![A damaged invented game](../../media/ios/damaged.en.webp)

## Tell us
<!-- step report code beb81a9b:SECURITY.md beb81a9b:CONTRIBUTING.md -->
[Open a report](https://github.com/sofianbll/oort-nx/issues/new/choose) with your device, your iOS version and Oort’s. No game, key or save.

![The end of Settings](../../media/ios/settings-end.en.webp)
