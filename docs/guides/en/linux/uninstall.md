---
title: Uninstall
system: linux
topic: uninstall
order: 12
minutes: 2
tried: Tested on a fresh GitHub machine running Ubuntu 24.04, with invented games and a simulated Steam client. Never tested on a player’s computer.
captures: missing:uninstall, missing:data-folder
---

## Remove the app
<!-- step remove checked 7b5fad9f:apps/pc/tests/linux/prove.sh -->
In the terminal, run `sudo apt remove oort-nx`. Your games stay in place.

<!-- missing uninstall: The uninstall page or terminal. -->

## Erase your library if you like
<!-- step library checked 7b5fad9f:apps/pc/tests/linux/prove.sh 7b5fad9f:apps/pc/src-tauri/src/lib.rs -->
With 0.6.2 or earlier, your library is in `~/.local/share/io.github.sofianbll.oort-nx.desktop`; with 0.6.3 or later, it is in `~/.local/share/app.oortnx.desktop`. If you keep Oort, delete neither: each may hold your library. To erase your library, settings and play time, delete the ones that exist.

<!-- missing data-folder: The data folder, with an invented library. -->
