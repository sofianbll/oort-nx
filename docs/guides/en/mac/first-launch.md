---
title: First launch
system: mac
topic: first-launch
order: 2
minutes: 4
tried: Automated checks used invented games. We did not launch a real game, transfer files on Google Drive or use a real controller with this version.
captures: missing:library-copy, tour-controller, tour-games, tour-services, tour-look
---

## Coming from 0.3.0?
<!-- step old code 7b5fad9f:core/OortLibrary/App/AppDataProfile.swift 7b5fad9f:CHANGELOG.md https://github.com/sofianbll/oort-nx/releases/tag/v0.5.0-beta.3 -->
Close 0.3.0 before opening Oort NX. Oort copies your library and checks every copied file without changing the original. Sign in to your services and grant macOS permissions again.

<!-- missing library-copy: The 0.3.0 library copy screen. -->

## Your controller
<!-- step controller checked 7b5fad9f:apps/mac/OortMac/Views/Setup/OnboardingView.swift 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_onboarding.py -->
The tour tells you whether Oort recognises your controller. If it does not, continue with the keyboard or mouse.

![Tour, step 2: controller](../../media/mac/tour-controller.en.webp)

## Games already here
<!-- step games checked 7b5fad9f:apps/mac/OortMac/Views/Setup/OnboardingView.swift 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_onboarding.py -->
Choose your game files folder and your game apps folder, then tick the games you want to add. **Continue** adds those games without moving or building anything. While Oort scans, **Continue without waiting** moves on without adding anything.

![Tour, step 4: invented games](../../media/mac/tour-games.en.webp)

## Services, later
<!-- step services checked 7b5fad9f:apps/mac/OortMac/Views/Setup/OnboardingView.swift 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_onboarding.py -->
**Google Drive**, **Nextendo**, **Steam** and **Save copies** are optional. Choose **Later** to continue without changing their setup.

![Tour, step 5: services](../../media/mac/tour-services.en.webp)

## Take the tour again
<!-- step again code 7b5fad9f:core/OortLibrary/Settings/SettingsCatalog.swift 7b5fad9f:PLAYER-GUIDE.md -->
In **Settings › General**, choose **Open** on the **Welcome setup** row. Oort does not reset your library.

![Tour, step 6: look and sound](../../media/mac/tour-look.en.webp)
