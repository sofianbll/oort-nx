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
Dans **Paramètres › Applications** de Windows, trouve Oort NX et choisis **Désinstaller**. Pour garder ta bibliothèque, laisse décochée l’option de suppression des données : elle efface les deux dossiers. Tes jeux restent en place.

<!-- missing uninstall: La page ou le terminal de désinstallation. -->

## Efface ta bibliothèque si tu veux
<!-- step library checked 7b5fad9f:apps/pc/tests/windows/prove.ps1 7b5fad9f:apps/pc/src-tauri/src/lib.rs -->
Jusqu’à la 0.6.2, Oort utilisait `%LOCALAPPDATA%\io.github.sofianbll.oort-nx.desktop` ; depuis la 0.6.3, il utilise `%LOCALAPPDATA%\app.oortnx.desktop` et peut encore utiliser l’ancien dossier si la copie a échoué. Si tu gardes Oort ou veux le réinstaller, garde les deux dossiers. Pour effacer ta bibliothèque, tes réglages et ton temps de jeu, mets les dossiers existants à la corbeille.

<!-- missing data-folder: Le dossier de données, avec une bibliothèque inventée. -->
