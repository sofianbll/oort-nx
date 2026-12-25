---
title: Essential settings
system: windows
topic: settings
order: 8
minutes: 4
tried: Tested on a fresh GitHub machine with invented games, a simulated Steam client and simulated services. A player launched a game on their PC with alpha.1 but hasn’t done so with this version.
captures: settings-appearance, settings-save, settings-home, settings-profile, game-options
---

## Colours and size
<!-- step look checked 7b5fad9f:apps/pc/companion/SettingRows.swift 7b5fad9f:apps/pc/tests/look.js -->
In **Settings › Appearance**, choose a theme and an interface size from 80 to 125%.

![Settings › Appearance](../../media/windows/settings-appearance.en.webp)

## Save
<!-- step save checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/walk.js -->
A dot marks pending changes. Choose **Save** to keep them or **Leave without saving** to discard them. When you close settings, Oort also offers **Keep editing**.

![The request to save](../../media/windows/settings-save.en.webp)

## Game folders
<!-- step folders checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Companion.swift -->
In **Settings › Home**, add or remove a game folder. Choose **Refresh library** to scan the folders again. Removing a folder deletes nothing from disk.

![Settings › Home](../../media/windows/settings-home.en.webp)

## Profiles
<!-- step profiles checked 7b5fad9f:apps/pc/companion/Companion.swift -->
In **Settings › Account**, choose **New profile**. The profile stays on this computer.

![Settings › Account](../../media/windows/settings-profile.en.webp)

## A game’s settings
<!-- step game checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/SettingRows.swift -->
For a recompiled game, **Options › All settings** shows the game’s declared settings that Oort can read. For a program or Steam game, you can open its folder or change its pictures and information.

![An invented game’s options](../../media/windows/game-options.en.webp)
