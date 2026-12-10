---
title: Add a prebuilt game (.app)
system: mac
topic: add-ported-app
order: 4
minutes: 3
tried: Automated checks used invented games. We did not launch a real game, transfer files on Google Drive or use a real controller with this version.
captures: settings-switch, tour-games, adopted
---

## Say where your apps are
<!-- step folder code 7b5fad9f:apps/mac/OortMac/Views/Settings/SettingsLibrarySection.swift 7b5fad9f:PLAYER-GUIDE.md -->
In **Settings › Switch › Game folders**, choose the folder containing your apps on the **Game apps** row. Changing folders does not move any apps.

![Settings › Switch](../../media/mac/settings-switch.en.webp)

## Refresh the library
<!-- step scan code 7b5fad9f:core/OortLibrary/Settings/SettingsCatalog.swift 7b5fad9f:PLAYER-GUIDE.md -->
If you changed the folder, choose **Save**. On the **Library refresh** row, choose **Refresh**. A prebuilt game runs without Xcode or its original files.

![Tour, step 4: invented games](../../media/mac/tour-games.en.webp)

## Or import a copy
<!-- step adopt checked 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_cloud_screens.py 7b5fad9f:apps/mac/OortMac/Views/AddGame/AddGameRows.swift -->
Open **Add Game…**, then choose **Add ported app**. Oort copies the app into your game apps folder and checks its signature. Only add what comes from a source you trust.

![The added app, with its content marked as unverified (picture in French)](../../media/mac/adopted.fr.webp)
