---
title: Uninstall
system: mac
topic: uninstall
order: 13
minutes: 2
tried: Automated checks used invented games. We did not launch a real game, transfer files on Google Drive or use a real controller with this version.
captures: missing:trash, missing:finder-library, missing:finder-saves
---

## Remove the app
<!-- step app code 7b5fad9f:PLAYER-GUIDE.md 7b5fad9f:core/OortLibrary/App/AppDataProfile.swift -->
Move Oort NX to the **Trash**. Your built games, files and saves stay.

<!-- missing trash: Oort NX dragged to the Trash. -->

## Erase its library if you like
<!-- step data code 7b5fad9f:core/OortLibrary/App/AppDataProfile.swift 7b5fad9f:docs/how-it-works/architecture.md -->
In the Finder, choose **Go › Go to Folder…** and open `~/Library/Application Support/Oort NX`. Set aside any save backups and key copies you want to keep. Then move the folder to the **Trash**.

<!-- missing finder-library: The Finder, Go to Folder with the path of Oort NX's folder. -->

## Games stay playable
<!-- step games code 7b5fad9f:docs/how-it-works/architecture.md 7b5fad9f:PLAYER-GUIDE.md -->
A built game is a Mac app that opens without Oort. By default, its local saves are in `~/Library/Application Support/nxnative`, outside Oort NX’s folder.

<!-- missing finder-saves: The Finder showing the nxnative folder of an invented game. -->
