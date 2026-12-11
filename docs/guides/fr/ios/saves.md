---
title: Sauvegardes
system: ios
topic: saves
order: 9
minutes: 3
tried: Essayé seulement sur simulateur (iPhone et iPad, iOS 27.2) avec des jeux inventés. Jamais sur un vrai appareil.
captures: game-more, settings, game-more
---

## Où elles sont
<!-- step where code beb81a9b:mobile/Sources/OortMobile/GameScreens.swift -->
Dans Fichiers, ouvre **Sur mon iPhone** ou **Sur mon iPad**, puis **Oort NX › games** et le dossier du jeu. Ses sauvegardes sont tous les éléments dont le nom commence par `save`, dont `save` et parfois `save_device`.

![La suite de la fiche d’un jeu](../../media/ios/game-more.fr.webp)

## Suivre un dossier
<!-- step follow code beb81a9b:mobile/Sources/OortMobile/GameScreens.swift beb81a9b:mobile/Sources/ShellHost/CloudSaveSyncCheck.swift -->
Sur la fiche, choisis **Suivre un dossier que vous choisissez**, ou ouvre **Réglages › Dossier suivi par les sauvegardes** pour tous les jeux. Les sauvegardes restent sur l’appareil tant que tu ne choisis pas de dossier dans Fichiers, par exemple dans iCloud Drive. La synchronisation n’a pas été essayée.

![La page Réglages](../../media/ios/settings.fr.webp)

## Avant de retirer un jeu
<!-- step copy code beb81a9b:mobile/Sources/OortMobile/Resources/Localizable.xcstrings -->
Touche **Retirer de cet appareil**, puis choisis **Retirer le jeu, garder ses sauvegardes**. Une sauvegarde supprimée ne revient pas.

![La suite de la fiche d’un jeu](../../media/ios/game-more.fr.webp)
