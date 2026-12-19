---
title: Troubleshooting
system: mac
topic: troubleshooting
order: 14
minutes: 5
tried: Automated checks used invented games. We did not launch a real game, transfer files on Google Drive or use a real controller with this version.
captures: settings-integrations, settings-engine, game-build, settings-cloud, settings-about
---

## A Steam game is missing
<!-- step steam code 7b5fad9f:PLAYER-GUIDE.md 7b5fad9f:apps/mac/OortMac/Views/Settings/SettingsSourcesSection.swift -->
In **Settings › Integrations**, check the Steam folder, then choose **Refresh** in the **Refresh Steam** row. Make sure the native Mac version is installed.

![Settings › Integrations](../../media/mac/settings-integrations.en.webp)

## Building is blocked
<!-- step build checked 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_build_gates.py 7b5fad9f:PLAYER-GUIDE.md -->
In **Settings › Switch › Engine**, check the engine and tool status. You can still play a game you have already built.

![Settings › Switch › Engine](../../media/mac/settings-engine.en.webp)

## Game files not found
<!-- step files code 7b5fad9f:PLAYER-GUIDE.md 7b5fad9f:apps/mac/OortMac/Views/GameOptions/GameOptionsView+Rows.swift -->
To rebuild, open **Game options › All settings › Mac app**, then choose **Attach sources…**. To play, the app is enough.

![An invented game, Build button (picture in French)](../../media/mac/game-build.fr.webp)

## The cloud library does not respond
<!-- step cloud checked 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_cloud_shelf.py 7b5fad9f:apps/mac/OortMac/Views/Settings/SettingsCloudLibrarySection.swift -->
In **Settings › Cloud library**, select **Show** under **Advanced**. If an account is connected, choose **Test** in the **Test connection** row. The account status shows the result.

![Settings › Cloud library](../../media/mac/settings-cloud.en.webp)

## Tell us
<!-- step report code 7b5fad9f:SECURITY.md 7b5fad9f:CONTRIBUTING.md -->
[Report the problem](https://github.com/sofianbll/oort-nx/issues) and include what you were doing, what you saw and your version numbers. Review the text from **Copy diagnostics** before pasting it. Do not attach any game, key or save.

![Settings › About in a 0.6.2 development build, with the Copy diagnostics control](../../media/mac/settings-about.en.webp)
