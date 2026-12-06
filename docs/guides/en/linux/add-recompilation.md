---
title: Add a recompilation
system: linux
topic: add-recompilation
order: 4
version: 0.1.0-alpha.2
minutes: 5
tried: Tried on a fresh GitHub machine (Ubuntu 24.04), with invented games and an invented Steam. Never on a player’s computer.
captures: folder-picker, needs-files, file-chosen, prepare
---

## Choose the folder
<!-- step folder checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Manifest.swift -->
Choose the **+** tile. In **Add game**, choose **A folder of games**, then the folder. Each game there is a folder with its `recomplauncher.json` file.

![Choosing a folder (captured on Windows)](../../media/windows/folder-picker.en.webp)

## See what is missing
<!-- step needs checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/walk.js -->
If a game asks for files, its button becomes **Choose files**.

![An invented game asking for a file (captured on Windows)](../../media/windows/needs-files.en.webp)

## Give your copy
<!-- step files checked 7b5fad9f:apps/pc/companion/Companion.swift 7b5fad9f:apps/pc/tests/play.js -->
On its page, choose your own file. Oort only remembers where it is, without copying it.

![The page with a file chosen (picture in French) (captured on Windows)](../../media/windows/file-chosen.fr.webp)

## Get it ready if needed
<!-- step prepare checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/play.js -->
**Get ready** runs the step the project planned. If it needs files copied or downloaded, do it in the project itself.

![The Get ready step (picture in French) (captured on Windows)](../../media/windows/prepare.fr.webp)
