---
title: Ajouter un jeu nx2android
system: android
topic: add-nx2android
order: 3
minutes: 3
tried: Essayé dans un émulateur (Android 10, 14 et 16) avec des jeux inventés. Jamais sur un vrai téléphone.
captures: which-games, missing:game-apk, library
---

## Fabrique l’app du jeu
<!-- step port elsewhere https://github.com/shirai91/nx2android -->
Sur un ordinateur, [nx2android](https://github.com/shirai91/nx2android) transforme ton propre jeu en app Android. Oort n’y participe pas, et nous n’avons pas essayé un vrai jeu.

![La page Les jeux qu’Oort trouve](../../media/android/which-games.fr.webp)

## Installe l’app du jeu
<!-- step install code 2db1c5ac:android/app/src/main/kotlin/io/github/sofianbll/oortnx/core/GameScanner.kt 2db1c5ac:android/tools/emulator_check.py -->
Suis les instructions de nx2android pour installer l’APK et les données du jeu. Oort détecte les apps lançables dont le paquet commence par `org.nx2a.`.

<!-- missing game-apk: Android pendant l’installation d’un jeu inventé. -->

## Reviens dans Oort
<!-- step found checked 2db1c5ac:android/tools/emulator_check.py -->
Oort actualise la liste à ton retour. Il affiche l’icône du jeu ou une lettre s’il ne peut pas lire l’icône. Si le jeu n’apparaît pas, touche **Réglages › Actualiser la bibliothèque**.

![La bibliothèque avec des jeux inventés](../../media/android/library.fr.webp)
