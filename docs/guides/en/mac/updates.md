---
title: Update
system: mac
topic: updates
order: 12
minutes: 2
tried: Automated checks used invented games. We did not launch a real game, transfer files on Google Drive or use a real controller with this version.
captures: settings-about, missing:update-dialog, dmg
---

## Check
<!-- step check code e044d4c7:apps/mac/OortMac/Views/Settings/SettingsAboutSection.swift e044d4c7:apps/mac/OortMac/Services/AppUpdater.swift -->
In **Settings › About**, choose **Check now**, or **View update** if a compatible update is already available. If an update needs a newer macOS, **About** shows the requirement and your current copy keeps working. When Oort checks at startup, it offers only compatible updates.

![Settings › About in a 0.6.2 development build, with manual checks only](../../media/mac/settings-about.en.webp)

## Install
<!-- step install code 7b5fad9f:docs/how-it-works/flows.md 7b5fad9f:CHANGELOG.md -->
Choose **Update** to have Oort download and verify the update, replace the app and reopen it if possible. If the update is ready, choose **Install**. Oort blocks installation during a build, a game session or a save operation.

<!-- missing update-dialog: The update window with an invented version. -->

## From 0.3.0 or earlier
<!-- step old code 7b5fad9f:CHANGELOG.md 7b5fad9f:PLAYER-GUIDE.fr.md -->
Install from the DMG once. Version 0.3.0 and earlier cannot update on their own.

![The DMG window from an earlier test](../../media/mac/dmg.webp)
