---
title: Sauvegardes
system: mac
topic: saves
order: 11
version: 0.5.0-beta.3
minutes: 4
tried: Vérifié par des contrôles automatiques avec des jeux inventés. Ni vrai jeu lancé, ni vrai transfert Drive, ni vraie manette avec cette version.
captures: missing:saves-panel, missing:save-import, settings-saves, settings-integrations
---

## Fais une copie
<!-- step backup code 7b5fad9f:apps/mac/OortMac/Views/GameOptions/SavesPanel.swift 7b5fad9f:PLAYER-GUIDE.fr.md -->
Jeu fermé : **Options du jeu › Sauvegardes › Créer une copie de sauvegarde**. Elle est datée et vérifiée.

<!-- missing saves-panel: Le panneau Sauvegardes avec un jeu inventé. -->

## Restaure
<!-- step restore code 7b5fad9f:apps/mac/OortMac/Views/GameOptions/SaveImportDetails.swift 7b5fad9f:PLAYER-GUIDE.fr.md -->
**Importer une sauvegarde…**, choisis la copie, lis l’aperçu, confirme. Oort copie d’abord la sauvegarde actuelle.

<!-- missing save-import: L’aperçu d’import, sauvegarde inventée. -->

## Synchronise, ou pas
<!-- step sync checked 7b5fad9f:apps/mac/OortMac/Views/Settings/SettingsCloudSavesSection.swift 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_settings_confirmations.py -->
**Réglages › Sauvegardes** : mets **Sauvegardes dans le cloud** sur **Désactivé**, **iCloud Drive** ou un dossier, que tu choisis avec **Choisir…** dans **Dossier des sauvegardes dans le cloud**. Remets **Désactivé** pour importer ou restaurer. La synchronisation ne remplace pas une copie.

![Réglages › Sauvegardes](../../media/mac/settings-saves.fr.webp)

## Steam et apps Mac
<!-- step steam code 7b5fad9f:docs/how-it-works/steam.md 7b5fad9f:PLAYER-GUIDE.md -->
Oort ne touche pas à leurs sauvegardes.

![Réglages › Intégrations](../../media/mac/settings-integrations.fr.webp)
