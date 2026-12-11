---
title: Mettre à jour
system: mac
topic: updates
order: 12
minutes: 2
tried: Vérifié par des contrôles automatiques avec des jeux inventés. Ni vrai jeu lancé, ni vrai transfert Drive, ni vraie manette avec cette version.
captures: settings-about, missing:update-dialog, dmg
---

## Cherche
<!-- step check checked 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_settings_confirmations.py 7b5fad9f:core/OortLibrary/Settings/SettingsCatalog.swift -->
Choisis **Réglages › Informations › Vérifier maintenant**, puis **Mise à jour** si la version est compatible. Si elle demande un macOS plus récent, **Informations** indique lequel et ta version continue de fonctionner. Lors de la vérification au lancement, Oort ne propose que les versions compatibles.

![Réglages › Informations, dans une copie d’essai](../../media/mac/settings-about.fr.webp)

## Installe
<!-- step install code 7b5fad9f:docs/how-it-works/flows.md 7b5fad9f:CHANGELOG.md -->
**Mise à jour** télécharge, vérifie, remplace et rouvre Oort. Cela attend la fin d’une compilation ou d’une partie.

<!-- missing update-dialog: La fenêtre de mise à jour avec une version inventée. -->

## Depuis la 0.3.0
<!-- step old code 7b5fad9f:CHANGELOG.md 7b5fad9f:PLAYER-GUIDE.fr.md -->
Elle ne sait pas passer seule à cette version : installe le DMG une fois.

![La fenêtre du DMG, capture d’un essai précédent](../../media/mac/dmg.webp)
