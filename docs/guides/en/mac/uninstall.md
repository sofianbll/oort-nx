---
title: Uninstall
system: mac
topic: uninstall
order: 13
minutes: 2
tried: Checked automatically with invented games. No real game started, no real Drive transfer and no real controller with this version.
captures: missing:trash, missing:profile-saves, missing:finder-library, missing:finder-saves
---

## Remove the app
<!-- step app code 7b5fad9f:PLAYER-GUIDE.md 7b5fad9f:core/OortLibrary/App/AppDataProfile.swift -->
Move Oort NX to the Trash. Your built games, files and saves stay.

<!-- missing trash: Oort NX dragged to the Trash. -->

## Keep your profiles’ saves
<!-- step keep code d3a0758f:engines/nxnative/NxnativeAdapter/Saves/SaveLocation.swift d3a0758f:core/OortLibrary/Library/LocalProfileStore.swift -->
If you added a profile, its saves are in the folder the next step erases. Close your games, then, in the Finder, choose **Go › Go to Folder…** and paste `~/Library/Application Support/Oort NX`. Copy `ProfileSaves` and `profiles.json` together to Documents: the second says which profile each save belongs to.

<!-- missing profile-saves: The Finder showing ProfileSaves and profiles.json, invented profiles. -->

## Erase its library if you like
<!-- step data code 7b5fad9f:core/OortLibrary/App/AppDataProfile.swift 7b5fad9f:docs/how-it-works/architecture.md -->
First copy what you want to keep somewhere else: your profiles’ saves, your save backups and the copy of your keys. In the Finder, choose **Go › Go to Folder…**, paste `~/Library/Application Support/Oort NX`, then move the folder to the Trash.

<!-- missing finder-library: The Finder, Go to Folder with the path of Oort NX's folder. -->

## Games stay playable
<!-- step games code 7b5fad9f:docs/how-it-works/architecture.md 7b5fad9f:PLAYER-GUIDE.md d3a0758f:engines/nxnative/NxnativeAdapter/Saves/SaveLocation.swift -->
A built game is a Mac app: it opens without Oort, with your first profile’s saves. These are in `~/Library/Application Support/nxnative`, outside Oort NX’s folder. Without Oort, the game does not open the saves of profiles you added.

<!-- missing finder-saves: The Finder showing the nxnative folder of an invented game. -->
