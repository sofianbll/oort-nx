---
title: Essential settings
system: android
topic: settings
order: 6
minutes: 2
tried: Tried in an emulator (Android 10, 14 and 16) with invented games. Never on a real phone.
captures: settings, sounds, cloud-look, thanks
---

## All on one page
<!-- step all checked 2db1c5ac:android/tools/emulator_check.py 2db1c5ac:android/app/src/main/kotlin/io/github/sofianbll/oortnx/core/Prefs.kt -->
In **Settings**, find the **Games** section and the **Sounds**, **Buttons**, **Cloud**, **Version** and **Credits** rows.

![The Settings page](../../media/android/settings.en.webp)

## Sounds
<!-- step sounds checked 2db1c5ac:android/tools/emulator_check.py -->
In **Settings › Sounds**, turn **Sounds** off or choose **Oort**, **Pollen**, **Umbra** or **Impulsion** under **Sound pack**. Nobody has listened to them on a real device yet.

![The Sounds page](../../media/android/sounds.en.webp)

## A still cloud
<!-- step calm checked 2db1c5ac:android/tools/emulator_check.py 2db1c5ac:android/app/src/main/kotlin/io/github/sofianbll/oortnx/core/Prefs.kt -->
In **Settings › Cloud**, turn on **Calm cloud** to stop the cloud moving. Until you choose, Oort follows Android’s **Remove animations** setting. The cloud also stops in battery saver mode.

![The Calm cloud setting](../../media/android/cloud-look.en.webp)

## Language
<!-- step language code 2db1c5ac:android/app/src/main/res/xml/locales.xml -->
Oort follows Android’s language setting and is available in French and English. On Android 13 or later, choose its language in Android’s settings for the app.

![The Credits page](../../media/android/thanks.en.webp)
