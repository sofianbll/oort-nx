---
title: Add a program or an emulator
system: linux
topic: add-program
order: 3
minutes: 3
tried: Tested on a fresh GitHub machine running Ubuntu 24.04, with invented games and a simulated Steam client. Never tested on a player’s computer.
captures: add, program-filled, program-icon
---

## Open Add game
<!-- step add checked 7b5fad9f:apps/pc/ui/app.js -->
Choose the **Add game** tile (plus sign), then **A program**.

![The Add game page (captured on Windows)](../../media/windows/add.en.webp)

## Choose the file
<!-- step program code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/ProgramFile.swift -->
In **Program**, choose the file to launch or the program’s menu entry. For an emulator, choose the game it should open in **Game file**.

![An invented program with a suggested name (captured on Windows)](../../media/windows/program-filled.en.webp)

## Add it
<!-- step finish code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Companion+Own.swift -->
Oort suggests a name and reads the program’s icon if available. Change the name if you like, then choose **Add to the library**.

![The invented program in the library, with its icon (captured on Windows)](../../media/windows/program-icon.en.webp)
