---
title: Dépannage
system: android
topic: troubleshooting
order: 10
minutes: 3
tried: Essayé dans un émulateur (Android 10, 14 et 16) avec des jeux inventés. Jamais sur un vrai téléphone.
captures: which-games, game, pad-test, settings
---

## Un jeu n’apparaît pas
<!-- step missing checked 2db1c5ac:android/tools/emulator_check.py 2db1c5ac:android/app/src/main/kotlin/io/github/sofianbll/oortnx/core/GameScanner.kt -->
Touche **Réglages › Actualiser la bibliothèque**. Si le jeu manque encore, ouvre **Réglages › Les jeux qu’Oort trouve**. Oort repère les apps lançables dont le paquet commence par `org.nx2a.`.

![La page Les jeux qu’Oort trouve](../../media/android/which-games.fr.webp)

## Un jeu ne démarre pas
<!-- step start code 2db1c5ac:android/app/src/main/res/values/strings.xml 2db1c5ac:android/app/src/main/kotlin/io/github/sofianbll/oortnx/core/GameLauncher.kt -->
Lance-le depuis le lanceur Android. S’il ne démarre pas non plus, le problème se produit aussi sans Oort.

![La fiche d’un jeu inventé](../../media/android/game.fr.webp)

## La manette répond mal
<!-- step pad checked 2db1c5ac:android/tools/emulator_check.py -->
Ouvre **Manettes › Essayer les boutons**. Si A et B sont inversés sur une manette à disposition Switch qu’Android ne reconnaît pas, active **Manettes › Inverser A et B**.

![La manette en points](../../media/android/pad-test.fr.webp)

## Raconte le problème
<!-- step report code 2db1c5ac:SECURITY.md 2db1c5ac:CONTRIBUTING.md -->
[Ouvre un signalement](https://github.com/sofianbll/oort-nx/issues/new/choose) avec ton appareil, ta version d’Android et celle d’Oort. Ne joins ni jeu, ni clé, ni sauvegarde.

![La page Réglages](../../media/android/settings.fr.webp)
