---
title: Ce qu’Oort lit, écrit et envoie
system: mac
topic: data
order: 15
minutes: 3
tried: Vérifié par des contrôles automatiques avec des jeux inventés. Ni vrai jeu lancé, ni vrai transfert Drive, ni vraie manette avec cette version.
captures: settings-integrations, settings-storage, settings-about, settings-cloud
---

## Lit
<!-- step reads code 7b5fad9f:docs/how-it-works/steam.md 7b5fad9f:docs/how-it-works/architecture.md -->
Oort lit les dossiers que tu choisis. Il consulte les listes de Steam au premier démarrage pour te proposer cette source, puis si tu l’actives. Pour compiler, il lit les fichiers de jeu et les clés nécessaires sur ce Mac.

![Réglages › Intégrations](../../media/mac/settings-integrations.fr.webp)

## Écrit
<!-- step writes code 7b5fad9f:docs/how-it-works/architecture.md 7b5fad9f:core/OortLibrary/App/AppDataProfile.swift -->
Oort écrit dans `~/Library/Application Support/Oort NX` et enregistre les apps qu’il compile, ainsi que les réglages et mods de ces jeux. Il ne modifie pas les fichiers de Steam. Les permissions limitent l’accès à la copie de tes clés à ton compte macOS.

![Réglages › Stockage](../../media/mac/settings-storage.fr.webp)

## Envoie, de lui-même
<!-- step alone code 7b5fad9f:core/OortLibrary/Resources/Localizable.xcstrings 7b5fad9f:docs/how-it-works/architecture.md -->
Par défaut, Oort vérifie les mises à jour sur GitHub ; il consulte GameBanana pour les mods à l’ouverture d’une fiche de jeu Switch. Pour chercher des images, notes et descriptions, il utilise le nom ou l’identifiant du jeu et parfois la langue. Il consulte des sources publiques comme Nlib, GameTDB, Steam, Wikidata et Wikipédia.

![Réglages › Informations dans une copie de développement 0.6.2, avec vérification manuelle seulement](../../media/mac/settings-about.fr.webp)

## Envoie, si tu le demandes
<!-- step asked code 7b5fad9f:core/OortLibrary/Resources/Localizable.xcstrings 7b5fad9f:PLAYER-GUIDE.md -->
Google Drive, Nextendo, SteamGridDB et IGDB sont facultatifs. Oort utilise le compte ou les identifiants que tu configures pour ces services. Compiler n’envoie ni fichier de jeu ni clé.

![Réglages › Bibliothèque cloud](../../media/mac/settings-cloud.fr.webp)
