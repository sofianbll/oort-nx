---
title: Update
system: android
topic: updates
order: 8
minutes: 2
tried: Tried in an emulator (Android 10, 14 and 16) with invented games. Never on a real phone.
captures: settings, missing:update-apk
---

## See your version
<!-- step check code 2db1c5ac:android/README.md 2db1c5ac:android/app/src/main/AndroidManifest.xml -->
Open **Settings**, then read the **Version** row in the **Oort NX** section. The app has no network access. It cannot look for updates.

![The Settings page](../../media/android/settings.en.webp)

## Install the new APK
<!-- step over code 2db1c5ac:android/app/build.gradle.kts https://github.com/sofianbll/oort-nx/releases/tag/android-v0.1.0-alpha.1 -->
Download the APK from the [releases page](https://github.com/sofianbll/oort-nx/releases) and open it without uninstalling Oort. Updating alpha.1 to alpha.2 kept a setting in an emulator. If Android refuses, uninstalling Oort would erase your settings and favourites, not your games.

<!-- missing update-apk: Android offering to update the app. -->
