---
title: Update
system: windows
topic: updates
order: 11
version: 0.1.0-alpha.2
minutes: 2
tried: Tried on a fresh GitHub machine, with invented games, an invented Steam and invented services. A player started a game on their PC with alpha.1, not yet with this one.
captures: settings-about, whats-new
---

## See your version
<!-- step check code 7b5fad9f:apps/pc/ui/app.js https://github.com/sofianbll/oort-nx/releases/tag/windows-v0.1.0-alpha.2 -->
It is in **Settings › About**, on the **Version** row, which opens the page of versions in your browser. Oort does not look for updates by itself on this system.

![Settings › About](../../media/windows/settings-about.en.webp)

## Install over it
<!-- step over checked 7b5fad9f:apps/pc/tests/windows/prove.ps1 7b5fad9f:apps/pc/tests/update.js -->
Run the new installer without uninstalling. The library, play time and settings stay; nothing new turns on by itself.

![What’s new, at the first start after the update (picture in French)](../../media/windows/whats-new.fr.webp)
