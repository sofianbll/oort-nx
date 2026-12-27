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
<!-- step build code 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_build_gates.py e00e161e:engines/nxnative/NxnativeAdapter/Setup/SetupCheck.swift e00e161e:apps/mac/OortMac/ViewModels/SetupCheckModel.swift 7b5fad9f:PLAYER-GUIDE.md https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components -->
In **Settings › Switch › Engine**, check the engine and tool status. You can still play a game you have already built.

![Settings › Switch › Engine](../../media/mac/settings-engine.en.webp)

Choose **Open Setup** and look at the **Metal compiler** card:

- **Not installed**: choose **Install**. Oort asks Apple for the tested version, even if your Xcode already has another one
- **Downloading…** or **Opening…**: wait for it to finish
- **Couldn’t install** or **Couldn’t open**: the sentence under the cards gives the cause and what to do. Then choose **Try again**, or **Download Oort NX** when only a newer version helps

For the other cards, [follow the steps to prepare the tools](add-switch.md#tools).

If building is still blocked, note the sentence shown and the Xcode version before reporting the problem.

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
