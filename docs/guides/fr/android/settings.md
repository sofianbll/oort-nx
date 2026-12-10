---
title: Réglages essentiels
system: android
topic: settings
order: 6
minutes: 2
tried: Essayé dans un émulateur (Android 10, 14 et 16) avec des jeux inventés. Jamais sur un vrai téléphone.
captures: settings, sounds, cloud-look, thanks
---

## Tout est sur une page
<!-- step all checked 2db1c5ac:android/tools/emulator_check.py 2db1c5ac:android/app/src/main/kotlin/io/github/sofianbll/oortnx/core/Prefs.kt -->
Dans **Réglages**, retrouve la section **Jeux** et les lignes **Sons**, **Boutons**, **Nuage**, **Version** et **Crédits**.

![La page Réglages](../../media/android/settings.fr.webp)

## Les sons
<!-- step sounds checked 2db1c5ac:android/tools/emulator_check.py -->
Dans **Réglages › Sons**, coupe **Sons** ou choisis **Oort**, **Pollen**, **Umbra** ou **Impulsion** dans **Pack de sons**. Personne ne les a encore écoutés sur un vrai appareil.

![La page Sons](../../media/android/sounds.fr.webp)

## Le nuage immobile
<!-- step calm checked 2db1c5ac:android/tools/emulator_check.py 2db1c5ac:android/app/src/main/kotlin/io/github/sofianbll/oortnx/core/Prefs.kt -->
Dans **Réglages › Nuage**, active **Nuage calme** pour immobiliser le nuage. Tant que tu n’as pas choisi, Oort suit **Supprimer les animations** d’Android. Le nuage s’immobilise aussi en mode économie d’énergie.

![Le réglage Nuage calme](../../media/android/cloud-look.fr.webp)

## La langue
<!-- step language code 2db1c5ac:android/app/src/main/res/xml/locales.xml -->
Oort suit la langue d’Android et s’affiche en français ou en anglais. À partir d’Android 13, choisis sa langue dans les réglages Android de l’app.

![La page Crédits](../../media/android/thanks.fr.webp)
