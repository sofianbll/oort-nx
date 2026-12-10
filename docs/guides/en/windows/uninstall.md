---
title: Uninstall
system: windows
topic: uninstall
order: 12
minutes: 2
tried: Tested on a fresh GitHub machine with invented games, a simulated Steam client and simulated services. A player launched a game on their PC with alpha.1 but hasn’t done so with this version.
captures: missing:uninstall, missing:data-folder
---

## Remove the app
<!-- step remove checked 7b5fad9f:apps/pc/tests/windows/prove.ps1 -->
In **Settings › Apps** on Windows, find Oort NX and choose **Uninstall**. Your games stay in place.

<!-- missing uninstall: The uninstall page or terminal. -->

## Erase your library if you like
<!-- step library checked 7b5fad9f:apps/pc/tests/windows/prove.ps1 7b5fad9f:apps/pc/src-tauri/src/lib.rs -->
By default, your library stays in `%LOCALAPPDATA%\io.github.sofianbll.oort-nx.desktop` through 0.6.2 and in `%LOCALAPPDATA%\app.oortnx.desktop` starting with 0.6.3. After an update, both folders may exist. To erase your library, settings and play time, delete these folders if they exist.

<!-- missing data-folder: The data folder, with an invented library. -->
