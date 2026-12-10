---
title: Install
system: mac
topic: install
order: 1
minutes: 5
tried: Checked automatically with invented games. No real game started, no real Drive transfer and no real controller with this version.
captures: missing:release-page, dmg, missing:gatekeeper, tour-welcome
---

## Download
<!-- step download code 7b5fad9f:README.fr.md 7b5fad9f:Package.swift https://github.com/sofianbll/oort-nx/releases/latest -->
Take the `.dmg` of the latest version from the [release page](https://github.com/sofianbll/oort-nx/releases/latest). You need an Apple silicon Mac and macOS 26 or later.

<!-- missing release-page: The release page, DMG visible. -->

## Drag to Applications
<!-- step drag checked 7b5fad9f:scripts/build_dmg.sh 7b5fad9f:scripts/style_dmg.py -->
Open the DMG and drop Oort NX on **Applications**.

![The DMG window, captured on an earlier trial](../../media/mac/dmg.webp)

## Go past the warning
<!-- step warning elsewhere https://support.apple.com/102445 https://github.com/sofianbll/oort-nx/releases/tag/v0.5.0-beta.3 -->
Apple has not notarised Oort NX. Try opening it and, if macOS blocks it, choose **Open Anyway** in **System Settings › Privacy & Security**, then confirm with **Open**. Do not turn off macOS protections ([Apple explains](https://support.apple.com/102445)).

<!-- missing gatekeeper: macOS refusing, then Open Anyway. -->

## Open Oort NX
<!-- step open checked 7b5fad9f:apps/mac/OortMac/Views/Setup/OnboardingView.swift 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_onboarding.py -->
**Welcome to Oort NX** appears. Choose **Skip setup** to skip the tour, or **Continue** to take it.

![Tour, step 1: welcome and language](../../media/mac/tour-welcome.en.webp)
