---
title: Troubleshooting
system: mac
topic: troubleshooting
order: 14
minutes: 5
tried: Checked automatically with invented games. No real game started, no real Drive transfer and no real controller with this version.
captures: settings-integrations, settings-engine, game-build, settings-cloud, settings-about
---

## A Steam game is missing
<!-- step steam code 7b5fad9f:PLAYER-GUIDE.md 7b5fad9f:apps/mac/OortMac/Views/Settings/SettingsSourcesSection.swift -->
**Settings › Integrations**: check the Steam folder, then **Refresh Steam**. The game must be installed and made for Mac.

![Settings › Integrations](../../media/mac/settings-integrations.en.webp)

## Building is blocked
<!-- step build checked 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_build_gates.py 7b5fad9f:PLAYER-GUIDE.md -->
**Settings › Switch › Engine** says what is wrong. A game already built still starts.

![Settings › Switch › Engine](../../media/mac/settings-engine.en.webp)

For the **Metal compiler**, [follow the Xcode and Metal setup steps](add-switch.md#tools), then check the card in Oort’s setup.

- if the card still says **Not installed**, choose **Install** on the card if the button is available
- if Oort says **Downloading…** or Xcode is still installing the component, wait for it to finish before checking again
- if the card says **Not certified**, choose **Install** followed by the expected version, if Oort offers that button

If building is still blocked, do not start a new build. Note the Xcode and Metal versions Oort shows before reporting the problem.

## Game files not found
<!-- step files code 7b5fad9f:PLAYER-GUIDE.md 7b5fad9f:apps/mac/OortMac/Views/GameOptions/GameOptionsView+Rows.swift -->
To rebuild: **Game options › All settings › Mac app › Attach sources…**. To play, the app is enough.

![An invented game, Build button (picture in French)](../../media/mac/game-build.fr.webp)

## The cloud does not answer
<!-- step cloud checked 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_cloud_shelf.py 7b5fad9f:apps/mac/OortMac/Views/Settings/SettingsCloudLibrarySection.swift -->
In **Settings › Cloud library**, choose **Test connection**. The status next to your account says whether it was tested.

![Settings › Cloud library](../../media/mac/settings-cloud.en.webp)

## Tell us
<!-- step report code 7b5fad9f:SECURITY.md 7b5fad9f:CONTRIBUTING.md -->
[Open a report](https://github.com/sofianbll/oort-nx/issues): what you were doing, what you saw, your versions. Read **Copy diagnostics** before pasting it. Attach no game, key or save.

![Settings › About](../../media/mac/settings-about.en.webp)
