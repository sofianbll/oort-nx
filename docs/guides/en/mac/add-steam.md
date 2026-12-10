---
title: Add your Steam games
system: mac
topic: add-steam
order: 5
minutes: 3
tried: Automated checks used invented games. We did not launch a real game, transfer files on Google Drive or use a real controller with this version.
captures: settings-integrations, settings-integrations, steam-spotlight
---

## Turn on Steam
<!-- step on checked 7b5fad9f:apps/mac/OortMac/Views/Settings/SettingsSourcesSection.swift 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_settings_confirmations.py -->
In **Settings › Integrations**, turn on **Steam**, then choose **Save**. Oort reads the list of installed games without changing Steam’s files.

![Settings › Integrations](../../media/mac/settings-integrations.en.webp)

## Refresh
<!-- step refresh code 7b5fad9f:apps/mac/OortMac/Views/Settings/SettingsSourcesSection.swift 7b5fad9f:docs/how-it-works/steam.md -->
On the **Refresh Steam** row, choose **Refresh** to scan again. Oort looks for native Mac games in your Steam libraries.

![Settings › Integrations](../../media/mac/settings-integrations.en.webp)

## Play
<!-- step play checked 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_profiles.py 7b5fad9f:docs/how-it-works/steam.md -->
Choose **Play** to ask Steam to launch the game. The automated check simulated that request.

![An invented Steam game](../../media/mac/steam-spotlight.en.webp)
