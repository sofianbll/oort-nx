---
title: Troubleshooting
system: ios
topic: troubleshooting
order: 12
minutes: 3
tried: Tried only in a simulator (iPhone and iPad, iOS 27.2) with invented games. Never on a real device.
captures: settings-end, code-refused, damaged, settings-end
---

## The app no longer opens
<!-- step expired code beb81a9b:mobile/Sources/OortMobile/SettingsScreens.swift beb81a9b:mobile/Sources/ShellHost/ProvisioningProfile.swift -->
The signature may have expired. If Oort can read the expiry date, a warning appears in **Settings** when 48 hours or less remain. Refresh Oort NX with the same tool and account without deleting the app, as iOS would erase your saves: we have not tried this.

![The end of Settings](../../media/ios/settings-end.en.webp)

## Oort cannot load the game’s code
<!-- step code checked beb81a9b:mobile/UITests/OortUITests.swift -->
If Oort says “This game's code could not be loaded,” add its `.framework` folder again, signed with the same certificate as Oort. The message mentions your Mac, but Oort for Mac cannot prepare games for iPhone or iPad yet.

![The error message when Oort cannot load the game’s code](../../media/ios/code-refused.en.webp)

## A game has an exclamation mark
<!-- step damaged checked beb81a9b:mobile/UITests/OortUITests.swift -->
In **Library**, tap the game to open its page. In **Home**, tap **See the problem** when that button appears. The game page gives the reason and may show details under **If something is wrong**.

![A damaged invented game](../../media/ios/damaged.en.webp)

## Tell us
<!-- step report code beb81a9b:SECURITY.md beb81a9b:CONTRIBUTING.md -->
[Report the problem](https://github.com/sofianbll/oort-nx/issues/new/choose) and include your device model and the versions of iOS and Oort. Do not attach any game, key or save.

![The end of Settings](../../media/ios/settings-end.en.webp)
