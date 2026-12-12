---
title: Sauvegardes
system: android
topic: saves
order: 7
minutes: 2
tried: Essayé dans un émulateur (Android 10, 14 et 16) avec des jeux inventés. Jamais sur un vrai téléphone.
captures: which-games, game-bottom
---

## Elles restent dans le jeu
<!-- step where code 2db1c5ac:android/README.md 2db1c5ac:android/app/src/main/res/values/strings.xml -->
Android ferme les fichiers d’un jeu aux autres apps. Oort ne peut ni les lire, ni les copier.

![La page Les jeux qu’Oort trouve](../../media/android/which-games.fr.webp)

## Exporte avant de désinstaller
<!-- step export code 2db1c5ac:android/app/src/main/res/values/strings.xml -->
Dans le menu pause du jeu, ouvre l’onglet **Game**, puis **Export save** (le jeu écrit ces libellés en anglais). Copie ensuite `Android/data/<paquet du jeu>/files/saves` sur un ordinateur : désinstaller le jeu efface la sauvegarde et son export. Sans cette copie, garde le jeu : rien de cela n’a été essayé avec un vrai jeu.

![Le bas de la fiche d’un jeu](../../media/android/game-bottom.fr.webp)
