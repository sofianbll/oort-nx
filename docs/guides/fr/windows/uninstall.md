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
**Paramètres Windows › Applications › Oort NX › Désinstaller**. Tes jeux ne sont pas touchés.

<!-- missing uninstall: La page ou le terminal de désinstallation. -->

## Efface ta bibliothèque si tu veux
<!-- step library checked 7b5fad9f:apps/pc/tests/windows/prove.ps1 7b5fad9f:apps/pc/src-tauri/src/lib.rs -->
Elle reste dans `%LOCALAPPDATA%\app.oortnx.desktop`. Supprime ce dossier pour oublier tes réglages et ton temps de jeu. Jusqu’à la 0.6.2, c’était `%LOCALAPPDATA%\io.github.sofianbll.oort-nx.desktop` : si tu gardes Oort, ne le supprime pas, il peut encore contenir ta bibliothèque.

<!-- missing data-folder: Le dossier de données, avec une bibliothèque inventée. -->
