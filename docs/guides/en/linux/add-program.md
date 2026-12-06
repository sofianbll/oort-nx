---
title: Add a program or an emulator
system: linux
topic: add-program
order: 3
version: 0.1.0-alpha.2
minutes: 3
tried: Tried on a fresh GitHub machine (Ubuntu 24.04), with invented games and an invented Steam. Never on a player’s computer.
captures: add, program-filled, program-icon
---

## Open Add game
<!-- step add checked 7b5fad9f:apps/pc/ui/app.js -->
Choose **Add game**, the **+** tile, then **A program**.

![The Add game page (captured on Windows)](../../media/windows/add.en.webp)

## Choose the file
<!-- step program code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/ProgramFile.swift -->
**Program** is the file to start, or its menu entry. For an emulator, **Game file** is the game it must open.

![An invented program, its name offered (captured on Windows)](../../media/windows/program-filled.en.webp)

## Add it
<!-- step finish code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Companion+Own.swift -->
Its name and icon come by themselves, read in its file. Change the name if you like, then **Add to the library**.

![The invented program in the library, with its icon (captured on Windows)](../../media/windows/program-icon.en.webp)
