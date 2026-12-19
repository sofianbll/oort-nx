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
<!-- step check code e044d4c7:apps/mac/OortMac/Views/Settings/SettingsAboutSection.swift e044d4c7:apps/mac/OortMac/Services/AppUpdater.swift -->
Dans **Réglages › Informations**, choisis **Vérifier maintenant**, ou **Voir la mise à jour** si une mise à jour compatible est déjà proposée. Si elle demande un macOS plus récent, **Informations** indique lequel et ta version continue de fonctionner. Au lancement, Oort ne propose que les mises à jour compatibles.

![Réglages › Informations dans une copie de développement 0.6.2, avec vérification manuelle seulement](../../media/mac/settings-about.fr.webp)

## Installe
<!-- step install code 7b5fad9f:docs/how-it-works/flows.md 7b5fad9f:CHANGELOG.md -->
Choisis **Mise à jour** pour télécharger, vérifier et remplacer l’app, puis la rouvrir si possible. Si la mise à jour est déjà prête, choisis **Installer**. Oort bloque l’installation pendant une compilation, une partie ou une opération sur les sauvegardes.

<!-- missing update-dialog: La fenêtre de mise à jour avec une version inventée. -->

## Depuis la 0.3.0 ou une version antérieure
<!-- step old code 7b5fad9f:CHANGELOG.md 7b5fad9f:PLAYER-GUIDE.fr.md -->
Installe le DMG une fois. La 0.3.0 et les versions antérieures ne peuvent pas se mettre à jour seules.

![La fenêtre du DMG, capture d’un essai précédent](../../media/mac/dmg.webp)
