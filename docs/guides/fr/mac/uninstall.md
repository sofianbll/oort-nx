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
Mets Oort NX à la Corbeille. Tes jeux compilés, tes fichiers et tes sauvegardes restent.

<!-- missing trash: Oort NX glissé vers la Corbeille. -->

## Garde les sauvegardes de tes profils
<!-- step keep code d3a0758f:engines/nxnative/NxnativeAdapter/Saves/SaveLocation.swift d3a0758f:core/OortLibrary/Library/LocalProfileStore.swift -->
Si tu as ajouté un profil, ses sauvegardes sont dans le dossier que l’étape suivante efface. Ferme tes jeux, puis, dans le Finder, choisis **Aller › Aller au dossier…** et colle `~/Library/Application Support/Oort NX`. Copie `ProfileSaves` et `profiles.json` ensemble dans Documents : le second dit à quel profil va chaque sauvegarde.

<!-- missing profile-saves: Le Finder montrant ProfileSaves et profiles.json, profils inventés. -->

## Efface sa bibliothèque si tu veux
<!-- step data code 7b5fad9f:core/OortLibrary/App/AppDataProfile.swift 7b5fad9f:docs/how-it-works/architecture.md -->
Copie d’abord ailleurs ce que tu veux garder : les sauvegardes de tes profils, tes copies de sauvegarde et la copie de tes clés. Dans le Finder, choisis **Aller › Aller au dossier…**, colle `~/Library/Application Support/Oort NX`, puis mets le dossier à la Corbeille.

<!-- missing finder-library: Le Finder, Aller au dossier avec le chemin du dossier d’Oort NX. -->

## Les jeux restent jouables
<!-- step games code 7b5fad9f:docs/how-it-works/architecture.md 7b5fad9f:PLAYER-GUIDE.md d3a0758f:engines/nxnative/NxnativeAdapter/Saves/SaveLocation.swift -->
Un jeu compilé est une app Mac : elle s’ouvre sans Oort, avec les sauvegardes de ton premier profil. Celles-ci sont dans `~/Library/Application Support/nxnative`, hors du dossier d’Oort NX. Sans Oort, le jeu n’ouvre pas celles des profils ajoutés.

<!-- missing finder-saves: Le Finder montrant le dossier nxnative d’un jeu inventé. -->
