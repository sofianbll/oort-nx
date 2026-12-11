---
title: Uninstall
system: mac
topic: uninstall
order: 13
minutes: 2
tried: Automated checks used invented games. We did not launch a real game, transfer files on Google Drive or use a real controller with this version.
captures: missing:trash, missing:profile-saves, missing:finder-library, missing:finder-saves
---

## Remove the app
<!-- step app code 7b5fad9f:PLAYER-GUIDE.md 7b5fad9f:core/OortLibrary/App/AppDataProfile.swift -->
Move Oort NX to the **Trash**. Your built games, files and saves stay.

<!-- missing trash: Oort NX dragged to the Trash. -->

## Keep what you don’t want to lose
<!-- step keep code d3a0758f:engines/nxnative/NxnativeAdapter/Saves/SaveLocation.swift d3a0758f:apps/mac/OortMac/ViewModels/AppViewModel+Saves.swift -->
The `Oort NX` folder holds the only saves of added profiles and guests (`ProfileSaves`), your save backups, your keys and your play time. To keep them, close your games. In the Finder, choose **Go › Go to Folder…**, paste `~/Library/Application Support`, then copy the whole `Oort NX` folder to Documents.

<!-- missing profile-saves: The Finder showing the copy of Oort NX’s folder in Documents. -->

## Erase its library if you like
<!-- step data code 7b5fad9f:core/OortLibrary/App/AppDataProfile.swift 7b5fad9f:docs/how-it-works/architecture.md -->
Check your copy first, if you made one. Then, in `~/Library/Application Support`, move the `Oort NX` folder to the Trash: everything in it goes too.

<!-- missing finder-library: The Finder, Go to Folder with the path of Oort NX's folder. -->

## Games stay playable
<!-- step games code 7b5fad9f:docs/how-it-works/architecture.md 7b5fad9f:PLAYER-GUIDE.md d3a0758f:engines/nxnative/NxnativeAdapter/Saves/SaveLocation.swift -->
A built game is a Mac app that opens without Oort, with your first profile’s saves. By default, these are in `~/Library/Application Support/nxnative`, outside Oort NX’s folder. Without Oort, the game does not open the saves of profiles you added.

<!-- missing finder-saves: The Finder showing the nxnative folder of an invented game. -->
