---
title: Dépannage
system: mac
topic: troubleshooting
order: 14
version: 0.5.0-beta.3
minutes: 5
tried: Vérifié par des contrôles automatiques avec des jeux inventés. Ni vrai jeu lancé, ni vrai transfert Drive, ni vraie manette avec cette version.
captures: settings-integrations, settings-engine, game-build, settings-cloud, settings-about
---

## Il manque un jeu Steam
<!-- step steam code 7b5fad9f:PLAYER-GUIDE.md 7b5fad9f:apps/mac/OortMac/Views/Settings/SettingsSourcesSection.swift -->
**Réglages › Intégrations** : vérifie le dossier Steam, puis **Actualiser Steam**. Le jeu doit être installé et fait pour Mac.

![Réglages › Intégrations](../../media/mac/settings-integrations.fr.webp)

## Compiler est bloqué
<!-- step build checked 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_build_gates.py 7b5fad9f:PLAYER-GUIDE.md -->
**Réglages › Switch › Moteur** dit ce qui ne va pas. Un jeu déjà compilé se lance quand même.

![Réglages › Switch › Moteur](../../media/mac/settings-engine.fr.webp)

## Fichiers du jeu introuvables
<!-- step files code 7b5fad9f:PLAYER-GUIDE.md 7b5fad9f:apps/mac/OortMac/Views/GameOptions/GameOptionsView+Rows.swift -->
Pour recompiler : **Options du jeu › Tous les réglages › App Mac › Associer les sources…**. Pour jouer, l’app suffit.

![Un jeu inventé, bouton Compiler](../../media/mac/game-build.fr.webp)

## Le cloud ne répond pas
<!-- step cloud checked 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_cloud_shelf.py 7b5fad9f:apps/mac/OortMac/Views/Settings/SettingsCloudLibrarySection.swift -->
Dans **Réglages › Bibliothèque cloud**, choisis **Tester la connexion**. Le statut à côté de ton compte dit si elle a été testée.

![Réglages › Bibliothèque cloud](../../media/mac/settings-cloud.fr.webp)

## Raconte le problème
<!-- step report code 7b5fad9f:SECURITY.md 7b5fad9f:CONTRIBUTING.md -->
[Ouvre un signalement](https://github.com/sofianbll/oort-nx/issues) : ce que tu faisais, ce que tu as vu, tes versions. Relis **Copier le diagnostic** avant de le coller. N’y joins ni jeu, ni clé, ni sauvegarde.

![Réglages › Informations](../../media/mac/settings-about.fr.webp)
