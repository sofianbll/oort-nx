---
title: Ajouter une app Mac
system: mac
topic: add-mac-app
order: 6
minutes: 2
tried: Vérifié par des contrôles automatiques avec des jeux inventés. Ni vrai jeu lancé, ni vrai transfert Drive, ni vraie manette avec cette version.
captures: settings-integrations, missing:mac-app-tile
---

## Ajoute-la
<!-- step add checked 7b5fad9f:apps/mac/Tests/CatalogAppChecks/MacShortcutProbe.swift 7b5fad9f:apps/mac/OortMac/Views/Settings/SettingsSourcesSection.swift -->
Dans **Réglages › Intégrations**, choisis **Ajouter une app…** sur la ligne **Apps Mac**. Tu peux aussi déposer un fichier `.app` à la fois sur la bibliothèque.

![Réglages › Intégrations](../../media/mac/settings-integrations.fr.webp)

## Ce qu’Oort fait
<!-- step what code 7b5fad9f:PLAYER-GUIDE.fr.md 7b5fad9f:core/OortLibrary/Catalog/MacShortcutRecord.swift -->
Oort ouvre l’app sans la modifier ni compter le temps. S’il ne la trouve plus, choisis **Retrouver l’app…**.

<!-- missing mac-app-tile: Une app Mac inventée dans la bibliothèque, options ouvertes. -->
