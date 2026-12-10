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
<!-- step check checked 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_settings_confirmations.py 7b5fad9f:core/OortLibrary/Settings/SettingsCatalog.swift -->
In **Settings › About**, choose **Check now**. To reopen the window for an available update, choose **View update**. By default, Oort also checks at launch if the last successful check was at least 24 hours ago.

![Settings › About, in a trial copy](../../media/mac/settings-about.en.webp)

## Install
<!-- step install code 7b5fad9f:docs/how-it-works/flows.md 7b5fad9f:CHANGELOG.md -->
Choose **Update** to have Oort download and verify the update, replace the app and reopen it if possible. If the update is ready, choose **Install**. Oort blocks installation during a build, a game session or a save operation.

<!-- missing update-dialog: The update window with an invented version. -->

## From 0.3.0 or earlier
<!-- step old code 7b5fad9f:CHANGELOG.md 7b5fad9f:PLAYER-GUIDE.fr.md -->
Install from the DMG once. Version 0.3.0 and earlier cannot update on their own.

![The DMG window from an earlier test](../../media/mac/dmg.webp)
