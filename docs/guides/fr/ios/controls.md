---
title: Manette et toucher
system: ios
topic: controls
order: 7
minutes: 3
tried: Essayé seulement sur simulateur (iPhone et iPad, iOS 27.2) avec des jeux inventés. Jamais sur un vrai appareil.
captures: ipad-home, controllers, mapping, controllers
---

## Au doigt
<!-- step touch checked beb81a9b:mobile/UITests/OortUITests.swift -->
Utilise les commandes au doigt sur iPhone en portrait ou en paysage, ou sur iPad. Les écrans ont aussi été essayés avec les plus grands caractères sur simulateur.

![L’accueil sur iPad](../../media/ios/ipad-home.fr.webp)

## À la manette
<!-- step pad checked beb81a9b:mobile/UITests/OortUITests.swift beb81a9b:mobile/Sources/OortMobile/OortNav.swift beb81a9b:mobile/Sources/ShellControllers/PadMapping.swift -->
Associe ta manette dans **Réglages › Bluetooth** sur iOS. Dans Oort, A valide, B revient et L ou R change d’onglet. Jamais essayé avec une vraie manette.

![La page Manettes](../../media/ios/controllers.fr.webp)

## Change les boutons
<!-- step map checked beb81a9b:mobile/UITests/OortUITests.swift beb81a9b:mobile/Sources/OortMobile/ControllersScreen.swift -->
Pour tous les jeux, ouvre **Manettes › Ce qu’envoie chaque bouton**. Pour un seul jeu, touche **Boutons de ce jeu** sur sa fiche. Pas essayé dans un vrai jeu.

![La page Boutons](../../media/ios/mapping.fr.webp)

## Commandes tactiles en jeu
<!-- step onscreen code beb81a9b:mobile/Sources/OortMobile/ControllersScreen.swift https://github.com/sofianbll/oort-nx/releases/tag/ios-v0.1.0-alpha.1 -->
Dans **Manettes › Commandes tactiles**, choisis la taille, la position du stick gauche et le mode 2D ou 3D. Pas essayé dans un vrai jeu.

![La page Manettes](../../media/ios/controllers.fr.webp)
