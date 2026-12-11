---
title: Ce qu’Oort lit, écrit et envoie
system: ios
topic: data
order: 13
minutes: 2
tried: Essayé seulement sur simulateur (iPhone et iPad, iOS 27.2) avec des jeux inventés. Jamais sur un vrai appareil.
captures: picker, settings, settings
---

## Lit
<!-- step reads code beb81a9b:mobile/Sources/OortMobile/FrameworkImport.swift beb81a9b:mobile/PROVENANCE.md -->
Oort lit les jeux que tu ajoutes et les dossiers que tu choisis dans Fichiers.

![Fichiers, d’Apple](../../media/ios/picker.fr.webp)

## Écrit
<!-- step writes code beb81a9b:mobile/Sources/OortMobile/FrameworkImport.swift beb81a9b:mobile/Sources/ShellHost/PlayHistoryStore.swift -->
Oort écrit les jeux, les sauvegardes et le temps de jeu dans son dossier visible dans Fichiers. Les réglages de l’app sont stockés séparément. Dans **Réglages › Données et sauvegardes**, choisis **Dossier des données de tous les jeux** ou **Dossier suivi par les sauvegardes**.

![La page Réglages](../../media/ios/settings.fr.webp)

## Envoie
<!-- step sends code beb81a9b:mobile/PROVENANCE.md beb81a9b:mobile/Sources/OortMobile/Resources/Localizable.xcstrings -->
Oort n’a pas de compte et n’envoie pas de données directement. Si tu choisis un dossier partagé, Oort peut y copier des sauvegardes. L’outil de signature, lui, contacte Apple avec ton compte.

![La page Réglages](../../media/ios/settings.fr.webp)
