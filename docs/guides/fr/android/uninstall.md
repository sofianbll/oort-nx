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
Appui long sur l’icône, puis désinstaller. Tes jeux restent, seuls les réglages d’Oort partent.

![La page Android de l’app (image en anglais)](../../media/android/app-info.en.webp)

## Retirer un jeu
<!-- step game code 2db1c5ac:android/app/src/main/kotlin/io/github/sofianbll/oortnx/core/GameLauncher.kt 2db1c5ac:android/app/src/main/res/values/strings.xml -->
[Exporte d’abord sa sauvegarde](saves.md), puis copie l’export sur un ordinateur : il est effacé avec le jeu. Ensuite, sur sa fiche, **Désinstaller** ouvre sa page Android.

![Le bas de la fiche d’un jeu](../../media/android/game-bottom.fr.webp)
