---
title: Troubleshooting
system: linux
topic: troubleshooting
order: 13
minutes: 5
tried: Tested on a fresh GitHub machine running Ubuntu 24.04, with invented games and a simulated Steam client. Never tested on a player’s computer.
captures: settings-home, damaged, crash, steam-cancel, online-results, home, settings-about
---

## A game is missing
<!-- step missing checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Companion.swift -->
Choose **Settings › Home › Refresh library**. For a recompiled game, check that a `recomplauncher.json` file lists it.

![Settings › Home (captured on Windows)](../../media/windows/settings-home.en.webp)

## The game is marked unreadable
<!-- step unreadable checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/walk.js -->
If Oort says **This game’s recomplauncher.json could not be read.**, get the file again from the project. If it says **This game’s recomplauncher.json is for a newer launcher.**, check the version the project requires.

![A damaged invented game (captured on Windows)](../../media/windows/damaged.en.webp)

## The game stops
<!-- step crash checked 7b5fad9f:apps/pc/src-tauri/src/lib.rs 7b5fad9f:apps/pc/tests/play.js -->
If Oort detects an error, a dialog shows the game’s message if it left one. Open **Details** or **Log** to find out more. Then check that the game starts on its own, outside Oort.

![The error message from an invented game that stopped (captured on Windows, in French)](../../media/windows/crash.fr.webp)

## Steam does not respond
<!-- step steam code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/SteamShelf.swift -->
If Oort shows **Steam is not installed on this computer.**, open Steam. Then choose **Settings › Home › Refresh library**. If Oort keeps waiting, check Steam’s window or choose **Cancel**.

![Waiting for Steam, with Cancel (picture in French) (captured on Windows)](../../media/windows/steam-cancel.fr.webp)

## Wrong cover, or none
<!-- step cover code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Online.swift -->
In **Options › All settings › Details and artwork**, choose the right game if online lookup is on, or add your own picture. For a program, you can also edit **Name**.

![Choosing the right game (picture in French) (captured on Windows)](../../media/windows/online-results.fr.webp)

## Oort does not detect the controller
<!-- step pad code 7b5fad9f:apps/pc/src-tauri/src/pad.rs 7b5fad9f:apps/pc/ui/pads.js -->
Press a controller button in Oort. If it still doesn’t show, unplug it and plug it in again. The test uses simulated controllers.

![The home screen with invented games (picture in French)](../../media/linux/home.fr.webp)

## Tell us
<!-- step report code 7b5fad9f:SECURITY.md 7b5fad9f:CONTRIBUTING.md -->
[Report the problem](https://github.com/sofianbll/oort-nx/issues/new/choose). Include what you were doing, what you saw and your Oort version. Do not attach any game, key or save.

![Settings › About in version 0.6.2 (captured on Windows)](../../media/windows/settings-about.en.webp)
