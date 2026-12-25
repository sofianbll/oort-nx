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
Through 0.6.2, Oort used `~/.local/share/io.github.sofianbll.oort-nx.desktop`; from 0.6.3 it uses `~/.local/share/app.oortnx.desktop` and may still use the old folder if the copy failed. If you keep Oort or plan to reinstall it, keep both folders. To erase your library, settings and play time, move the folders that exist to the Trash.

<!-- missing data-folder: The data folder, with an invented library. -->
