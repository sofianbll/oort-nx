---
title: Désinstaller
system: windows
topic: uninstall
order: 12
minutes: 2
tried: Essayé sur une machine neuve de GitHub, avec des jeux inventés, un faux Steam et de faux services. Un joueur a lancé un jeu sur son PC avec l’alpha.1, pas encore avec celle-ci.
captures: missing:uninstall, missing:data-folder
---

## Retire l’app
<!-- step remove checked 7b5fad9f:apps/pc/tests/windows/prove.ps1 -->
Dans **Paramètres › Applications** de Windows, trouve Oort NX et choisis **Désinstaller**. Tes jeux restent en place.

<!-- missing uninstall: La page ou le terminal de désinstallation. -->

## Efface ta bibliothèque si tu veux
<!-- step library checked 7b5fad9f:apps/pc/tests/windows/prove.ps1 7b5fad9f:apps/pc/src-tauri/src/lib.rs -->
Par défaut, ta bibliothèque reste dans `%LOCALAPPDATA%\io.github.sofianbll.oort-nx.desktop` jusqu’à la 0.6.2 et dans `%LOCALAPPDATA%\app.oortnx.desktop` à partir de la 0.6.3. Après une mise à jour, les deux dossiers peuvent exister. Pour effacer ta bibliothèque, tes réglages et ton temps de jeu, supprime ces dossiers s’ils existent.

<!-- missing data-folder: Le dossier de données, avec une bibliothèque inventée. -->
