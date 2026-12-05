---
title: Install
system: android
topic: install
order: 1
version: 0.1.0-alpha.1
minutes: 4
tried: Tried in an emulator (Android 10, 14 and 16) with invented games. Never on a real phone.
captures: missing:release-page, missing:unknown-source, app-info, home
---

## Download the APK
<!-- step download code 2db1c5ac:android/app/build.gradle.kts https://github.com/sofianbll/oort-nx/releases/tag/android-v0.1.0-alpha.1 -->
Take `Oort-NX-Android-0.1.0-alpha.2.apk` from the [release page](https://github.com/sofianbll/oort-nx/releases/tag/android-v0.1.0-alpha.2), on your device. You need Android 10 or later.

<!-- missing release-page: The release page in the phone’s browser. -->

## Allow your browser
<!-- step allow code 2db1c5ac:android/README.md https://github.com/sofianbll/oort-nx/releases/tag/android-v0.1.0-alpha.1 -->
Android asks whether this source may install apps. Accept for this file, then take the permission back if you like.

<!-- missing unknown-source: Android’s unknown-source request, then Play Protect if it warns. -->

## Good to know: its own identifier
<!-- step key code 2db1c5ac:android/README.md https://github.com/sofianbll/oort-nx/releases/tag/android-v0.1.0-alpha.1 -->
This alpha has its own identifier: it installs beside a final version.

![Android’s page for the app, with no permission requested](../../media/android/app-info.en.webp)

## Open Oort NX alpha
<!-- step open checked 2db1c5ac:android/tools/emulator_check.py -->
The app finds by itself the nx2android games already installed.

![The home screen with invented games](../../media/android/home.en.webp)
