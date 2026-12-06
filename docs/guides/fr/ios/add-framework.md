---
title: Ajouter un jeu (.framework)
system: ios
topic: add-framework
order: 5
version: 0.1.0-alpha.1
minutes: 3
tried: Essayé seulement sur simulateur (iPhone et iPad, iOS 27.2) avec des jeux inventés. Jamais sur un vrai appareil.
captures: empty, picker, import-refused
---

## Ce qu’il faut
<!-- step know code beb81a9b:mobile/Sources/OortMobile/Resources/Localizable.xcstrings beb81a9b:mobile/Sources/OortMobile/FrameworkImport.swift -->
Un dossier `DmGame….framework`, signé avec le même compte que l’app. Oort sur Mac ne sait pas encore en faire, et aucun vrai jeu n’a été essayé.

![L’app sans aucun jeu](../../media/ios/empty.fr.webp)

## Choisis le dossier
<!-- step pick checked beb81a9b:mobile/UITests/OortUITests.swift beb81a9b:mobile/Sources/OortMobile/FrameworkImport.swift -->
**Ajouter un jeu**, puis le dossier dans Fichiers. Oort le copie chez lui et laisse l’original.

![Fichiers, d’Apple](../../media/ios/picker.fr.webp)

## Si Oort refuse
<!-- step refused checked beb81a9b:mobile/UITests/OortUITests.swift -->
Lis le message : ce n’est pas un jeu, il pointe vers des fichiers hors de son dossier, il manque de la place, la signature diffère, ou la copie a échoué. Touche **OK**. Rien n’a changé.

![Le message d’un dossier refusé](../../media/ios/import-refused.fr.webp)
