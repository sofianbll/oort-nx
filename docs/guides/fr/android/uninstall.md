---
title: Désinstaller
system: android
topic: uninstall
order: 9
minutes: 1
tried: Essayé dans un émulateur (Android 10, 14 et 16) avec des jeux inventés. Jamais sur un vrai téléphone.
captures: app-info, game-bottom
---

## Retirer Oort
<!-- step oort code 2db1c5ac:android/app/src/main/AndroidManifest.xml -->
Sur la fiche d’Oort dans les réglages Android, touche **Désinstaller**. Tes jeux restent, mais Oort perd ses données locales, dont tes favoris et les dates de lancement.

![La page Android de l’app (image en anglais)](../../media/android/app-info.en.webp)

## Retirer un jeu
<!-- step game code 2db1c5ac:android/app/src/main/kotlin/io/github/sofianbll/oortnx/core/GameLauncher.kt 2db1c5ac:android/app/src/main/res/values/strings.xml -->
[Exporte ta sauvegarde et vérifie la copie sur ton ordinateur](saves.md) : la désinstallation efface la sauvegarde et son export. Sur la fiche du jeu dans Oort, touche **Désinstaller** pour ouvrir sa fiche Android. Sur cette fiche, touche **Désinstaller**.

![Le bas de la fiche d’un jeu](../../media/android/game-bottom.fr.webp)
