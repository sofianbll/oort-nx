---
title: Saves
system: mac
topic: saves
order: 11
minutes: 4
tried: Automated checks used invented games. We did not launch a real game, transfer files on Google Drive or use a real controller with this version.
captures: missing:saves-panel, missing:save-import, settings-saves, settings-integrations
---

## Make a copy
<!-- step backup code 7b5fad9f:apps/mac/OortMac/Views/GameOptions/SavesPanel.swift 7b5fad9f:PLAYER-GUIDE.fr.md -->
Close the built game. In **Game options › Saves**, choose **Back up now**. The backup only holds the active profile: repeat for each profile.

<!-- missing saves-panel: The Saves panel with an invented game. -->

## Restore
<!-- step restore code 7b5fad9f:apps/mac/OortMac/Views/GameOptions/SaveImportDetails.swift 7b5fad9f:PLAYER-GUIDE.fr.md -->
Close the game and, in **Settings › Saves**, set **Cloud saves** to **Off**. In **Game options › Saves**, choose **Import save…**, then the dated backup where Oort stored it, and review the preview. Oort backs up the current save before replacing it.

<!-- missing save-import: The import preview, invented save. -->

## Sync, or not
<!-- step sync checked 7b5fad9f:apps/mac/OortMac/Views/Settings/SettingsCloudSavesSection.swift 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_settings_confirmations.py -->
In **Settings › Saves**, set **Cloud saves** to **Off** or **iCloud Drive**. To use another folder, select **Choose…** in the **Cloud saves folder** row. Syncing only covers your first profile and does not replace a backup.

![Settings › Saves](../../media/mac/settings-saves.en.webp)

## Steam and Mac apps
<!-- step steam code 7b5fad9f:docs/how-it-works/steam.md 7b5fad9f:PLAYER-GUIDE.md -->
Oort does not touch their saves.

![Settings › Integrations](../../media/mac/settings-integrations.en.webp)
