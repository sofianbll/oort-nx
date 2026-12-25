---
title: Saves
system: windows
topic: saves
order: 10
minutes: 2
tried: Tested on a fresh GitHub machine with invented games, a simulated Steam client and simulated services. A player launched a game on their PC with alpha.1 but hasn’t done so with this version.
captures: game-page, game-options
---

## They stay with the game
<!-- step where code 7b5fad9f:apps/pc/companion/Places.swift 7b5fad9f:apps/pc/companion/Companion.swift -->
Oort does not read, copy or move saves. They stay wherever the game stores them.

![An invented game’s page](../../media/windows/game-page.en.webp)

## Make a backup
<!-- step copy code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/src-tauri/src/lib.rs -->
Choose **Options › All settings › Files › Open folder** to open the game’s folder. Copy its saves yourself; some games keep them elsewhere.

![An invented game’s options](../../media/windows/game-options.en.webp)
