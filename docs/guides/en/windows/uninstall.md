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
In **Settings › Apps** on Windows, find Oort NX and choose **Uninstall**. To keep your library, leave the option to delete application data unchecked: it removes both data folders. Your games stay in place.

<!-- missing uninstall: The uninstall page or terminal. -->

## Erase your library if you like
<!-- step library checked 7b5fad9f:apps/pc/tests/windows/prove.ps1 7b5fad9f:apps/pc/src-tauri/src/lib.rs -->
Through 0.6.2, Oort used `%LOCALAPPDATA%\io.github.sofianbll.oort-nx.desktop`; from 0.6.3 it uses `%LOCALAPPDATA%\app.oortnx.desktop` and may still use the old folder if the copy failed. If you keep Oort or plan to reinstall it, keep both folders. To erase your library, settings and play time, move the folders that exist to the Recycle Bin.

<!-- missing data-folder: The data folder, with an invented library. -->
