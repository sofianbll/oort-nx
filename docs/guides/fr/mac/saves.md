---
title: Sauvegardes
system: mac
topic: saves
order: 11
minutes: 4
tried: Vérifié par des contrôles automatiques avec des jeux inventés. Ni vrai jeu lancé, ni vrai transfert Drive, ni vraie manette avec cette version.
captures: missing:saves-panel, missing:save-import, settings-saves, settings-integrations
---

## Fais une copie
<!-- step backup code 7b5fad9f:apps/mac/OortMac/Views/GameOptions/SavesPanel.swift 7b5fad9f:PLAYER-GUIDE.fr.md -->
Ferme le jeu compilé. Dans **Options du jeu › Sauvegardes**, choisis **Créer une copie de sauvegarde**. Elle est datée et vérifiée.

<!-- missing saves-panel: Le panneau Sauvegardes avec un jeu inventé. -->

## Restaure
<!-- step restore code 7b5fad9f:apps/mac/OortMac/Views/GameOptions/SaveImportDetails.swift 7b5fad9f:PLAYER-GUIDE.fr.md -->
Ferme le jeu et désactive la synchronisation pour ce jeu. Dans **Options du jeu › Sauvegardes**, choisis **Importer une sauvegarde…**, sélectionne la copie, puis vérifie l’aperçu avant de confirmer. Oort copie la sauvegarde actuelle avant de la remplacer.

<!-- missing save-import: L’aperçu d’import, sauvegarde inventée. -->

## Synchronise, ou pas
<!-- step sync checked 7b5fad9f:apps/mac/OortMac/Views/Settings/SettingsCloudSavesSection.swift 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_settings_confirmations.py -->
Dans **Réglages › Sauvegardes**, règle **Sauvegardes dans le cloud** sur **Désactivé** ou **iCloud Drive**. Pour utiliser un autre dossier, choisis **Choisir…** sur la ligne **Dossier des sauvegardes dans le cloud**. La synchronisation ne remplace pas une copie.

![Réglages › Sauvegardes](../../media/mac/settings-saves.fr.webp)

## Steam et apps Mac
<!-- step steam code 7b5fad9f:docs/how-it-works/steam.md 7b5fad9f:PLAYER-GUIDE.md -->
Oort ne touche pas à leurs sauvegardes.

![Réglages › Intégrations](../../media/mac/settings-integrations.fr.webp)
