---
title: Manette et toucher
system: android
topic: controls
order: 5
minutes: 3
tried: Essayé dans un émulateur (Android 10, 14 et 16) avec des jeux inventés. Jamais sur un vrai téléphone.
captures: home, pad-home, pad-held, controllers
---

## Au doigt
<!-- step touch checked 2db1c5ac:android/tools/emulator_check.py -->
Tu peux naviguer et lancer un jeu au doigt. En émulateur, les cibles tactiles vérifiées mesurent au moins 48 dp.

![L’accueil avec des jeux inventés](../../media/android/home.fr.webp)

## À la manette
<!-- step pad checked 2db1c5ac:android/tools/emulator_check.py 2db1c5ac:android/app/src/main/kotlin/io/github/sofianbll/oortnx/core/PadKeys.kt -->
Utilise la croix ou les sticks pour naviguer, et L1 ou R1 pour changer d’onglet.
- A valide et B revient par défaut, ou ✕ et ○ sur PlayStation
- X ouvre les **Détails** du jeu sélectionné et Y ouvre la recherche
- Dans **Bibliothèque**, appuie sur le stick droit pour changer le tri
- Start ouvre les options du jeu sélectionné ou les **Réglages** si aucun jeu n’est sélectionné

![L’accueil à la manette](../../media/android/pad-home.fr.webp)

## Essaie tes boutons
<!-- step test checked 2db1c5ac:android/tools/emulator_check.py 2db1c5ac:android/app/src/main/kotlin/io/github/sofianbll/oortnx/core/PadMonitor.kt -->
Ouvre **Manettes › Essayer les boutons** et appuie sur un bouton pour le voir s’allumer. Pour fermer, maintiens A ou B, ou ✕ ou ○ sur PlayStation. Vérifié avec une manette simulée, pas une vraie.

![Des boutons allumés sur la manette en points (image en anglais)](../../media/android/pad-held.en.webp)

## Inverse A et B
<!-- step swap checked 2db1c5ac:android/tools/emulator_check.py 2db1c5ac:android/app/src/main/kotlin/io/github/sofianbll/oortnx/core/Prefs.kt -->
Si Android ne reconnaît pas la disposition Switch de ta manette, active **Manettes › Inverser A et B**.

![La page Manettes](../../media/android/controllers.fr.webp)
