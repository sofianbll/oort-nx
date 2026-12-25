---
title: Installer avec un ordinateur (iloader, SideStore)
system: ios
topic: install-iloader
order: 2
minutes: 20
tried: Jamais essayé par nous. Les étapes viennent des pages officielles, lues le 25 novembre 2026.
captures: missing:localdevvpn, missing:iloader, missing:iloader-install, missing:trust, missing:sidestore, missing:sidestore-ipa, empty
---

## Prépare l’iPhone
<!-- step vpn elsewhere https://docs.sidestore.io/docs/installation/prerequisites -->
Il lui faut un code, le Wi-Fi et l’app **LocalDevVPN**, connectée : suis la [préparation SideStore](https://docs.sidestore.io/docs/installation/prerequisites). Le 10 décembre 2026, LocalDevVPN n’était plus sur l’App Store. Sans cette app, cette méthode ne marche pas.

<!-- missing localdevvpn: LocalDevVPN connecté. -->

## Installe iloader
<!-- step iloader elsewhere https://iloader.app -->
Prends-le seulement sur [iloader.app](https://iloader.app) ou son dépôt GitHub. Sous Windows il faut iTunes ; sous Linux, usbmuxd.

<!-- missing iloader: La fenêtre d’iloader. -->

## Installe SideStore
<!-- step sidestore elsewhere https://docs.sidestore.io/docs/installation/install -->
Branche l’iPhone, ouvre iloader et connecte-toi avec le compte secondaire. Choisis l’appareil, puis **Install SideStore (Stable)**.

<!-- missing iloader-install: iloader, appareil choisi. -->

## Fais confiance
<!-- step trust elsewhere https://docs.sidestore.io/docs/installation/install -->
Sur l’iPhone : **Réglages › Général › VPN et gestion de l’appareil**, ton compte, puis **Faire confiance**. Ensuite **Confidentialité et sécurité › Mode développeur** : l’appareil redémarre.

<!-- missing trust: Les deux pages des Réglages iOS. -->

## Termine SideStore
<!-- step refresh elsewhere https://docs.sidestore.io/docs/installation/install -->
Connecte LocalDevVPN, ouvre SideStore avec le même compte, puis dans **My Apps** touche **7 DAYS** une première fois.

<!-- missing sidestore: SideStore, onglet My Apps. -->

## Ajoute Oort NX
<!-- step oort elsewhere https://github.com/sofianbll/oort-nx/releases/tag/ios-v0.1.0-alpha.1 https://docs.sidestore.io/docs/faq -->
Télécharge `Oort-NX-iOS-0.1.0-alpha.1-unsigned.ipa` sur la [page de la version](https://github.com/sofianbll/oort-nx/releases/tag/ios-v0.1.0-alpha.1) et ajoute-le dans SideStore. Il prend une place sur les trois d’un compte gratuit.

<!-- missing sidestore-ipa: SideStore pendant l’ajout de l’IPA. -->

## Ouvre Oort NX
<!-- step open checked beb81a9b:mobile/UITests/OortUITests.swift -->
La première page dit **Aucun jeu ici pour l’instant**. C’est normal.

![L’app sans aucun jeu](../../media/ios/empty.fr.webp)
