---
title: Controller and touch
system: android
topic: controls
order: 5
minutes: 3
tried: Tried in an emulator (Android 10, 14 and 16) with invented games. Never on a real phone.
captures: home, pad-home, pad-held, controllers
---

## By touch
<!-- step touch checked 2db1c5ac:android/tools/emulator_check.py -->
Use touch to navigate and launch a game. The touch targets checked in the emulator are at least 48 dp.

![The home screen with invented games](../../media/android/home.en.webp)

## With a controller
<!-- step pad checked 2db1c5ac:android/tools/emulator_check.py 2db1c5ac:android/app/src/main/kotlin/io/github/sofianbll/oortnx/core/PadKeys.kt -->
Use the D-pad or sticks to move, and L1 or R1 to change tabs.
- by default, A confirms and B goes back. On PlayStation, use ✕ to confirm and ○ to go back
- X opens **Details** for the selected game, and Y opens search
- In **Library**, press the right stick to change the sort order
- Start opens the selected game’s options, or **Settings** if no game is selected

![The home screen with a controller](../../media/android/pad-home.en.webp)

## Try your buttons
<!-- step test checked 2db1c5ac:android/tools/emulator_check.py 2db1c5ac:android/app/src/main/kotlin/io/github/sofianbll/oortnx/core/PadMonitor.kt -->
Open **Controllers › Try the buttons** and press a button to see it light up. To close, hold A or B, or ✕ or ○ on PlayStation. Checked with a simulated controller, not a real one.

![Pressed buttons lit up on the controller diagram](../../media/android/pad-held.en.webp)

## Swap A and B
<!-- step swap checked 2db1c5ac:android/tools/emulator_check.py 2db1c5ac:android/app/src/main/kotlin/io/github/sofianbll/oortnx/core/Prefs.kt -->
If Android does not recognise your controller’s Switch layout, turn on **Controllers › Swap A and B**.

![The Controllers page](../../media/android/controllers.en.webp)
