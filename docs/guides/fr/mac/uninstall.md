---
title: Désinstaller
system: mac
topic: uninstall
order: 13
minutes: 2
tried: Vérifié par des contrôles automatiques avec des jeux inventés. Ni vrai jeu lancé, ni vrai transfert Drive, ni vraie manette avec cette version.
captures: missing:trash, missing:finder-library, missing:finder-saves
---

## Retire l’app
<!-- step app code 7b5fad9f:PLAYER-GUIDE.md 7b5fad9f:core/OortLibrary/App/AppDataProfile.swift -->
Mets Oort NX à la **Corbeille**. Tes jeux compilés, tes fichiers et tes sauvegardes restent.

<!-- missing trash: Oort NX glissé vers la Corbeille. -->

## Efface sa bibliothèque si tu veux
<!-- step data code 7b5fad9f:core/OortLibrary/App/AppDataProfile.swift 7b5fad9f:docs/how-it-works/architecture.md -->
Dans le Finder, choisis **Aller › Aller au dossier…** et ouvre `~/Library/Application Support/Oort NX`. Mets de côté les copies de sauvegarde et de clés que tu veux garder. Mets ensuite le dossier à la **Corbeille**.

<!-- missing finder-library: Le Finder, Aller au dossier avec le chemin du dossier d’Oort NX. -->

## Les jeux restent jouables
<!-- step games code 7b5fad9f:docs/how-it-works/architecture.md 7b5fad9f:PLAYER-GUIDE.md -->
Un jeu compilé est une app Mac qui s’ouvre sans Oort. Par défaut, ses sauvegardes locales sont dans `~/Library/Application Support/nxnative`, hors du dossier d’Oort NX.

<!-- missing finder-saves: Le Finder montrant le dossier nxnative d’un jeu inventé. -->
