---
title: Ajouter un jeu (.framework)
system: ios
topic: add-framework
order: 5
minutes: 3
tried: Essayé seulement sur simulateur (iPhone et iPad, iOS 27.2) avec des jeux inventés. Jamais sur un vrai appareil.
captures: empty, picker, import-refused
---

## Ce qu’il faut
<!-- step know code beb81a9b:mobile/Sources/OortMobile/Resources/Localizable.xcstrings beb81a9b:mobile/Sources/OortMobile/FrameworkImport.swift -->
Choisis un dossier `DmGame….framework` signé avec le même certificat qu’Oort. La signature de l’app doit permettre de charger ce dossier. Oort sur Mac ne sait pas encore préparer de jeu pour iPhone ou iPad, et aucun vrai jeu n’a été essayé.

![L’app sans aucun jeu](../../media/ios/empty.fr.webp)

## Choisis le dossier
<!-- step pick checked beb81a9b:mobile/UITests/OortUITests.swift beb81a9b:mobile/Sources/OortMobile/FrameworkImport.swift -->
Touche **Ajouter un jeu**, puis choisis le dossier dans Fichiers. Oort le copie dans son dossier et laisse l’original en place.

![Fichiers, d’Apple](../../media/ios/picker.fr.webp)

## Si Oort refuse
<!-- step refused checked beb81a9b:mobile/UITests/OortUITests.swift -->
Lis le message pour connaître le motif du refus. Il peut signaler un dossier invalide, des liens symboliques, un manque de place, une signature incompatible ou un échec de copie. Touche **OK**.

![Le message d’un dossier refusé](../../media/ios/import-refused.fr.webp)
