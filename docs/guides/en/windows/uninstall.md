---
title: Uninstall
system: windows
topic: uninstall
order: 12
minutes: 2
tried: Tried on a fresh GitHub machine, with invented games, an invented Steam and invented services. A player started a game on their PC with alpha.1, not yet with this one.
captures: missing:uninstall, missing:data-folder
---

## Remove the app
<!-- step remove checked 7b5fad9f:apps/pc/tests/windows/prove.ps1 -->
**Windows Settings › Apps › Oort NX › Uninstall**. Your games are not touched.

<!-- missing uninstall: The uninstall page or terminal. -->

## Erase your library if you like
<!-- step library checked 7b5fad9f:apps/pc/tests/windows/prove.ps1 7b5fad9f:apps/pc/src-tauri/src/lib.rs -->
It stays in `%LOCALAPPDATA%\app.oortnx.desktop`. Delete that folder to forget your settings and play time. Through 0.6.2, it was `%LOCALAPPDATA%\io.github.sofianbll.oort-nx.desktop`: if you keep Oort, do not delete it, it may still hold your library.

<!-- missing data-folder: The data folder, with an invented library. -->
