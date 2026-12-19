---
title: Installer
system: mac
topic: install
order: 1
minutes: 5
tried: Vérifié par des contrôles automatiques avec des jeux inventés. Ni vrai jeu lancé, ni vrai transfert Drive, ni vraie manette avec cette version.
captures: missing:release-page, dmg, missing:gatekeeper, tour-welcome
---

## Télécharge
<!-- step download code 7b5fad9f:README.fr.md 7b5fad9f:Package.swift https://github.com/sofianbll/oort-nx/releases/latest -->
Prends le `.dmg` de la dernière version sur la [page des versions](https://github.com/sofianbll/oort-nx/releases/latest). Il faut un Mac à puce Apple et macOS 26 ou plus récent.

<!-- missing release-page: La page de la version, DMG visible. -->

## Glisse dans Applications
<!-- step drag checked 7b5fad9f:scripts/build_dmg.sh 7b5fad9f:scripts/style_dmg.py -->
Ouvre le DMG et dépose Oort NX sur **Applications**.

![La fenêtre du DMG, capture d’un essai précédent](../../media/mac/dmg.webp)

## Passe l’avertissement
<!-- step warning elsewhere https://support.apple.com/102445 https://github.com/sofianbll/oort-nx/releases/tag/v0.5.0-beta.3 -->
Oort NX n’est pas notarié par Apple. Essaie de l’ouvrir et, si macOS le bloque, choisis **Ouvrir quand même** dans **Réglages Système › Confidentialité et sécurité**, puis confirme avec **Ouvrir**. Ne coupe pas les protections de macOS ([Apple l’explique](https://support.apple.com/102445)).

<!-- missing gatekeeper: Le refus de macOS, puis Ouvrir quand même. -->

## Ouvre Oort NX
<!-- step open checked 7b5fad9f:apps/mac/OortMac/Views/Setup/OnboardingView.swift 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_onboarding.py -->
**Bienvenue dans Oort NX** s’affiche. Choisis **Passer les premiers pas** pour sauter l’accueil, ou **Continuer** pour le suivre.

![Accueil, étape 1 : bienvenue et langue](../../media/mac/tour-welcome.fr.webp)
