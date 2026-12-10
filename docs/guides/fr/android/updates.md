---
title: Mettre à jour
system: android
topic: updates
order: 8
minutes: 2
tried: Essayé dans un émulateur (Android 10, 14 et 16) avec des jeux inventés. Jamais sur un vrai téléphone.
captures: settings, missing:update-apk
---

## Regarde ta version
<!-- step check code 2db1c5ac:android/README.md 2db1c5ac:android/app/src/main/AndroidManifest.xml -->
Ouvre **Réglages**, puis lis la ligne **Version**, dans la section **Oort NX**. L’app n’a pas accès au réseau. Elle ne peut pas chercher de mise à jour.

![La page Réglages](../../media/android/settings.fr.webp)

## Installe le nouvel APK
<!-- step over code 2db1c5ac:android/app/build.gradle.kts https://github.com/sofianbll/oort-nx/releases/tag/android-v0.1.0-alpha.1 -->
Télécharge l’APK sur la [page des versions](https://github.com/sofianbll/oort-nx/releases) et ouvre-le sans désinstaller Oort. L’alpha.2 peut remplacer l’alpha.1 et conserver tes réglages. Aucune mise à jour n’a encore été essayée.

<!-- missing update-apk: Android qui propose de mettre à jour l’app. -->
