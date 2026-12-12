---
title: Update
system: mac
topic: updates
order: 12
minutes: 2
tried: Checked automatically with invented games. No real game started, no real Drive transfer and no real controller with this version.
captures: settings-about, missing:update-dialog, dmg
---

## Check
<!-- step check checked 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_settings_confirmations.py 7b5fad9f:core/OortLibrary/Settings/SettingsCatalog.swift -->
Choose **Settings › About › Check now**, then **Update** if the version is compatible. If it needs a newer macOS, **About** shows which version you need and your current copy keeps working. When Oort checks at startup, it only offers compatible updates.

![Settings › About, in a trial copy](../../media/mac/settings-about.en.webp)

## Install
<!-- step install code 7b5fad9f:docs/how-it-works/flows.md 7b5fad9f:CHANGELOG.md -->
**Update** downloads, checks, replaces and reopens Oort. It waits for a build or a game to end.

<!-- missing update-dialog: The update window with an invented version. -->

## From 0.3.0
<!-- step old code 7b5fad9f:CHANGELOG.md 7b5fad9f:PLAYER-GUIDE.fr.md -->
It cannot move to this version by itself: install the DMG once.

![The DMG window, captured on an earlier trial](../../media/mac/dmg.webp)
