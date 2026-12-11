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
Avec la 0.6.2 ou avant, ta bibliothèque est dans `%LOCALAPPDATA%\io.github.sofianbll.oort-nx.desktop` ; avec la 0.6.3 ou après, dans `%LOCALAPPDATA%\app.oortnx.desktop`. Si tu gardes Oort, ne supprime aucun des deux : chacun peut contenir ta bibliothèque. Pour effacer ta bibliothèque, tes réglages et ton temps de jeu, supprime ceux qui existent.

<!-- missing data-folder: Le dossier de données, avec une bibliothèque inventée. -->
