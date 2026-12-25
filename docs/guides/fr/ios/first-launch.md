---
title: Premier lancement
system: ios
topic: first-launch
order: 4
minutes: 2
tried: Essayé seulement sur simulateur (iPhone et iPad, iOS 27.2) avec des jeux inventés. Jamais sur un vrai appareil.
captures: empty, home-swiped, library
---

## Une bibliothèque vide
<!-- step empty checked beb81a9b:mobile/UITests/OortUITests.swift beb81a9b:mobile/Sources/OortMobile/Resources/Localizable.xcstrings -->
L’app ne contient aucun jeu, et le dit. **Ajouter un jeu** ouvre Fichiers.

![L’app sans aucun jeu](../../media/ios/empty.fr.webp)

## À la une
<!-- step home checked beb81a9b:mobile/UITests/OortUITests.swift -->
Glisse la grande image pour changer de jeu. Tu peux aussi ouvrir sa fiche et ses options, ou toucher **Jouer**.

![À la une, un autre jeu inventé](../../media/ios/home-swiped.fr.webp)

## La bibliothèque
<!-- step tabs checked beb81a9b:mobile/UITests/OortUITests.swift beb81a9b:mobile/Sources/OortMobile/LibraryView.swift -->
Recherche un jeu par son nom. Dans **Trier**, choisis **Dernière partie** ou **Nom**. Touche **+** pour ajouter un jeu.

![La bibliothèque avec des jeux inventés](../../media/ios/library.fr.webp)
