---
title: Uninstall
system: linux
topic: uninstall
order: 12
minutes: 2
tried: Tried on a fresh GitHub machine (Ubuntu 24.04), with invented games and an invented Steam. Never on a player’s computer.
captures: missing:uninstall, missing:data-folder
---

## Remove the app
<!-- step remove checked 7b5fad9f:apps/pc/tests/linux/prove.sh -->
`sudo apt remove oort-nx`. Your games are not touched.

<!-- missing uninstall: The uninstall page or terminal. -->

## Erase your library if you like
<!-- step library checked 7b5fad9f:apps/pc/tests/linux/prove.sh 7b5fad9f:apps/pc/src-tauri/src/lib.rs -->
It stays in `~/.local/share/app.oortnx.desktop`. Delete that folder to forget your settings and play time. Through 0.6.2, it was `~/.local/share/io.github.sofianbll.oort-nx.desktop`: if you keep Oort, do not delete it, it may still hold your library.

<!-- missing data-folder: The data folder, with an invented library. -->
