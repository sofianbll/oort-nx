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
Dans le terminal, lance `sudo apt remove oort-nx`. Tes jeux restent en place.

<!-- missing uninstall: La page ou le terminal de désinstallation. -->

## Efface ta bibliothèque si tu veux
<!-- step library checked 7b5fad9f:apps/pc/tests/linux/prove.sh 7b5fad9f:apps/pc/src-tauri/src/lib.rs -->
Par défaut, ta bibliothèque reste dans `~/.local/share/io.github.sofianbll.oort-nx.desktop` jusqu’à la 0.6.2 et dans `~/.local/share/app.oortnx.desktop` à partir de la 0.6.3. Après une mise à jour, les deux dossiers peuvent exister. Pour effacer ta bibliothèque, tes réglages et ton temps de jeu, supprime ces dossiers s’ils existent.

<!-- missing data-folder: Le dossier de données, avec une bibliothèque inventée. -->
