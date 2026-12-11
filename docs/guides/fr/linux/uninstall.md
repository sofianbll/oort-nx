---
title: Désinstaller
system: linux
topic: uninstall
order: 12
minutes: 2
tried: Essayé sur une machine neuve de GitHub (Ubuntu 24.04), avec des jeux inventés et un faux Steam. Jamais sur l’ordinateur d’un joueur.
captures: missing:uninstall, missing:data-folder
---

## Retire l’app
<!-- step remove checked 7b5fad9f:apps/pc/tests/linux/prove.sh -->
`sudo apt remove oort-nx`. Tes jeux ne sont pas touchés.

<!-- missing uninstall: La page ou le terminal de désinstallation. -->

## Efface ta bibliothèque si tu veux
<!-- step library checked 7b5fad9f:apps/pc/tests/linux/prove.sh 7b5fad9f:apps/pc/src-tauri/src/lib.rs -->
Elle reste dans `~/.local/share/app.oortnx.desktop`. Supprime ce dossier pour oublier tes réglages et ton temps de jeu. Jusqu’à la 0.6.2, c’était `~/.local/share/io.github.sofianbll.oort-nx.desktop` : si tu gardes Oort, ne le supprime pas, il peut encore contenir ta bibliothèque.

<!-- missing data-folder: Le dossier de données, avec une bibliothèque inventée. -->
