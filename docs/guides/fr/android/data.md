---
title: Ce qu’Oort lit, écrit et envoie
system: android
topic: data
order: 11
minutes: 2
tried: Essayé dans un émulateur (Android 10, 14 et 16) avec des jeux inventés. Jamais sur un vrai téléphone.
captures: which-games, settings, app-info
---

## Lit
<!-- step reads code 2db1c5ac:android/app/src/main/kotlin/io/github/sofianbll/oortnx/core/GameScanner.kt 2db1c5ac:android/app/src/main/AndroidManifest.xml -->
Oort lit la liste des apps lançables et retient les paquets dont le nom commence par `org.nx2a.`.

![La page Les jeux qu’Oort trouve](../../media/android/which-games.fr.webp)

## Écrit
<!-- step writes code 2db1c5ac:android/app/src/main/kotlin/io/github/sofianbll/oortnx/core/Prefs.kt -->
Oort enregistre ses réglages, tes favoris et la date et l’heure du dernier lancement depuis Oort. Il n’écrit rien dans tes jeux.

![La page Réglages](../../media/android/settings.fr.webp)

## Envoie
<!-- step sends checked 2db1c5ac:android/app/src/main/AndroidManifest.xml 2db1c5ac:android/tools/emulator_check.py -->
Rien. L’app ne demande aucune autorisation à Android, pas même le réseau. Si tu touches un lien dans **Crédits**, il s’ouvre dans ton navigateur.

![La page Android de l’app : aucune autorisation (image en anglais)](../../media/android/app-info.en.webp)
