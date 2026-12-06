---
title: Désinstaller
system: ios
topic: uninstall
order: 11
version: 0.1.0-alpha.1
minutes: 1
tried: Essayé seulement sur simulateur (iPhone et iPad, iOS 27.2) avec des jeux inventés. Jamais sur un vrai appareil.
captures: game-more, picker
---

## Retirer un jeu
<!-- step game code beb81a9b:mobile/Sources/OortMobile/GameScreens.swift beb81a9b:mobile/Sources/OortMobile/Resources/Localizable.xcstrings -->
Sur sa fiche, **Supprimer de cet appareil**, puis **Supprimer le jeu, garder ses sauvegardes** ou **Supprimer le jeu et ses sauvegardes**.

![La suite de la fiche d’un jeu](../../media/ios/game-more.fr.webp)

## Retirer l’app
<!-- step app code beb81a9b:mobile/App/project.yml beb81a9b:mobile/Sources/OortMobile/FrameworkImport.swift -->
iOS supprime avec elle ses jeux et ses sauvegardes. Copie d’abord le dossier Oort NX depuis Fichiers.

![Fichiers, d’Apple](../../media/ios/picker.fr.webp)
