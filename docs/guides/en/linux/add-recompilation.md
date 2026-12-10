---
title: Add a recompilation
system: linux
topic: add-recompilation
order: 4
minutes: 5
tried: Tried on a fresh GitHub machine (Ubuntu 24.04), with invented games and an invented Steam. Never on a player’s computer.
captures: folder-picker, needs-files, file-chosen, prepare
---

## Choose the folder
<!-- step folder checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Manifest.swift -->
Open **Add game**, the tile with a plus sign. Choose **A folder of games**, then pick the folder to scan. Oort looks there for `recomplauncher.json` files.

![Choosing a folder (captured on Windows)](../../media/windows/folder-picker.en.webp)

## See what is missing
<!-- step needs checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/walk.js -->
If the game needs you to pick a file, its button says **Choose files**. If it needs a file copied into its folder, choose **Open folder**.

![An invented game asking for a file (captured on Windows)](../../media/windows/needs-files.en.webp)

## Give your copy
<!-- step files checked 7b5fad9f:apps/pc/companion/Companion.swift 7b5fad9f:apps/pc/tests/play.js -->
On the game’s page, choose your copy under **Files**. Oort only remembers where it is, without copying it.

![The page with a file chosen (picture in French) (captured on Windows)](../../media/windows/file-chosen.fr.webp)

## Get it ready if needed
<!-- step prepare checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/play.js -->
In the library, **Get ready** opens the game page. On the game’s page, choose **Get ready** to run the project’s setup step. If Oort asks you to copy a file into the game’s folder, do that before running setup.

![The Get ready step (picture in French) (captured on Windows)](../../media/windows/prepare.fr.webp)
