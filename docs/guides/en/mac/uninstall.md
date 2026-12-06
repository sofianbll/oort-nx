---
title: Uninstall
system: mac
topic: uninstall
order: 13
version: 0.5.0-beta.3
minutes: 2
tried: Checked automatically with invented games. No real game started, no real Drive transfer and no real controller with this version.
captures: missing:trash, missing:finder-library, missing:finder-saves
---

## Remove the app
<!-- step app code 7b5fad9f:PLAYER-GUIDE.md 7b5fad9f:core/OortLibrary/App/AppDataProfile.swift -->
Move Oort NX to the Trash. Your built games, files and saves stay.

<!-- missing trash: Oort NX dragged to the Trash. -->

## Erase its library if you like
<!-- step data code 7b5fad9f:core/OortLibrary/App/AppDataProfile.swift 7b5fad9f:docs/how-it-works/architecture.md -->
In the Finder, choose **Go › Go to Folder…**, paste `~/Library/Application Support/Oort NX`, then move the folder to the Trash. Careful: your save backups and the copy of your keys are there too.

<!-- missing finder-library: The Finder, Go to Folder with the path of Oort NX's folder. -->

## Games stay playable
<!-- step games code 7b5fad9f:docs/how-it-works/architecture.md 7b5fad9f:PLAYER-GUIDE.md -->
A built game is a Mac app: it opens without Oort. Its saves are in `~/Library/Application Support/nxnative`, outside Oort NX’s folder.

<!-- missing finder-saves: The Finder showing the nxnative folder of an invented game. -->
