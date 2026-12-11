---
title: Désinstaller
system: mac
topic: uninstall
order: 13
minutes: 2
tried: Vérifié par des contrôles automatiques avec des jeux inventés. Ni vrai jeu lancé, ni vrai transfert Drive, ni vraie manette avec cette version.
captures: missing:trash, missing:profile-saves, missing:finder-library, missing:finder-saves
---

## Retire l’app
<!-- step app code 7b5fad9f:PLAYER-GUIDE.md 7b5fad9f:core/OortLibrary/App/AppDataProfile.swift -->
Mets Oort NX à la **Corbeille**. Tes jeux compilés, tes fichiers et tes sauvegardes restent.

<!-- missing trash: Oort NX glissé vers la Corbeille. -->

## Garde ce que tu ne veux pas perdre
<!-- step keep code d3a0758f:engines/nxnative/NxnativeAdapter/Saves/SaveLocation.swift d3a0758f:apps/mac/OortMac/ViewModels/AppViewModel+Saves.swift -->
Le dossier `Oort NX` contient les seules sauvegardes des profils ajoutés et des invités (`ProfileSaves`), tes copies de sauvegarde, tes clés et ton temps de jeu. Pour les garder, ferme tes jeux. Dans le Finder, choisis **Aller › Aller au dossier…**, colle `~/Library/Application Support`, puis copie tout le dossier `Oort NX` dans Documents.

<!-- missing profile-saves: Le Finder montrant la copie du dossier d’Oort NX dans Documents. -->

## Efface sa bibliothèque si tu veux
<!-- step data code 7b5fad9f:core/OortLibrary/App/AppDataProfile.swift 7b5fad9f:docs/how-it-works/architecture.md -->
Vérifie d’abord ta copie, si tu en as fait une. Dans `~/Library/Application Support`, mets ensuite le dossier `Oort NX` à la Corbeille : tout ce qu’il contient part avec lui.

<!-- missing finder-library: Le Finder, Aller au dossier avec le chemin du dossier d’Oort NX. -->

## Les jeux restent jouables
<!-- step games code 7b5fad9f:docs/how-it-works/architecture.md 7b5fad9f:PLAYER-GUIDE.md d3a0758f:engines/nxnative/NxnativeAdapter/Saves/SaveLocation.swift -->
Un jeu compilé est une app Mac qui s’ouvre sans Oort, avec les sauvegardes de ton premier profil. Par défaut, celles-ci sont dans `~/Library/Application Support/nxnative`, hors du dossier d’Oort NX. Sans Oort, le jeu n’ouvre pas celles des profils ajoutés.

<!-- missing finder-saves: Le Finder montrant le dossier nxnative d’un jeu inventé. -->
