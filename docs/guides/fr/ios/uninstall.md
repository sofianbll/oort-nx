---
title: Désinstaller
system: ios
topic: uninstall
order: 11
minutes: 1
tried: Essayé seulement sur simulateur (iPhone et iPad, iOS 27.2) avec des jeux inventés. Jamais sur un vrai appareil.
captures: game-more, picker
---

## Retirer un jeu
<!-- step game code beb81a9b:mobile/Sources/OortMobile/GameScreens.swift beb81a9b:mobile/Sources/OortMobile/Resources/Localizable.xcstrings -->
Sur la fiche du jeu, touche **Retirer de cet appareil**. Choisis **Retirer le jeu, garder ses sauvegardes** ou **Retirer le jeu et ses sauvegardes**.

![La suite de la fiche d’un jeu](../../media/ios/game-more.fr.webp)

## Retirer l’app
<!-- step app code beb81a9b:mobile/App/project.yml beb81a9b:mobile/Sources/OortMobile/FrameworkImport.swift -->
Copie d’abord le dossier Oort NX depuis Fichiers. Quand tu supprimes l’app, iOS efface les jeux et les sauvegardes stockés dans ce dossier.

![Fichiers, d’Apple](../../media/ios/picker.fr.webp)
