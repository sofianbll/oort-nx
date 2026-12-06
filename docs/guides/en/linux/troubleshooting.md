---
title: Troubleshooting
system: linux
topic: troubleshooting
order: 13
version: 0.1.0-alpha.2
minutes: 5
tried: Tried on a fresh GitHub machine (Ubuntu 24.04), with invented games and an invented Steam. Never on a player’s computer.
captures: settings-home, damaged, crash, steam-cancel, online-results, home, settings-about
---

## A game is missing
<!-- step missing checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Companion.swift -->
**Settings › Home › Refresh library**. For a recompilation, check that its folder holds `recomplauncher.json`.

![Settings › Home (captured on Windows)](../../media/windows/settings-home.en.webp)

## The game is marked unreadable
<!-- step unreadable checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/walk.js -->
Oort says **This game’s recomplauncher.json could not be read.** or **This game’s recomplauncher.json is for a newer launcher.** Take the file again from the project.

![A damaged invented game (captured on Windows)](../../media/windows/damaged.en.webp)

## The game stops
<!-- step crash checked 7b5fad9f:apps/pc/src-tauri/src/lib.rs 7b5fad9f:apps/pc/tests/play.js -->
A window says the game stopped and shows the message it left. **Details** and **Log** hold more. Then check that the game starts on its own, outside Oort.

![The message of an invented game that stops (picture in French) (captured on Windows)](../../media/windows/crash.fr.webp)

## Steam does not answer
<!-- step steam code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/SteamShelf.swift -->
Read the message: **Steam is not installed on this computer.** or **Steam did not receive the request. Try again.** Open Steam once, then **Settings › Home › Refresh library**. If it keeps waiting, look at Steam’s window, or choose **Cancel**.

![Waiting for Steam, with Cancel (picture in French) (captured on Windows)](../../media/windows/steam-cancel.fr.webp)

## Wrong cover, or none
<!-- step cover code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Online.swift -->
**Options › Pictures and information**: choose the right game, change the name, or take a picture of yours. Without information online, a program only has its icon.

![Choosing the right game (picture in French) (captured on Windows)](../../media/windows/online-results.fr.webp)

## The controller is not seen
<!-- step pad code 7b5fad9f:apps/pc/src-tauri/src/pad.rs 7b5fad9f:apps/pc/ui/pads.js -->
Press a button with the Oort window in front, then unplug it and plug it in again. Not tried with a real controller.

![The home screen with invented games (picture in French)](../../media/linux/home.fr.webp)

## Tell us
<!-- step report code 7b5fad9f:SECURITY.md 7b5fad9f:CONTRIBUTING.md -->
[Open a report](https://github.com/sofianbll/oort-nx/issues/new/choose): what you were doing, what you saw, your version. Attach no game, key or save.

![Settings › About (captured on Windows)](../../media/windows/settings-about.en.webp)
