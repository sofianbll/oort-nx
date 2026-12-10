---
title: Ce qu’Oort lit, écrit et envoie
system: linux
topic: data
order: 14
minutes: 2
tried: Essayé sur une machine neuve de GitHub (Ubuntu 24.04), avec des jeux inventés et un faux Steam. Jamais sur l’ordinateur d’un joueur.
captures: settings-integrations, settings-about, setup-online
---

## Lit
<!-- step reads code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/SteamShelf.swift 7b5fad9f:apps/pc/companion/ProgramFile.swift -->
Oort lit les dossiers et les programmes que tu ajoutes, dont le nom et l’icône du programme s’ils sont disponibles. Si Steam est activé, Oort lit ses listes de jeux installés et ses images, sans lire ton compte ni tes sauvegardes.

![Réglages › Intégrations (capturé sous Windows)](../../media/windows/settings-integrations.fr.webp)

## Écrit
<!-- step writes code 7b5fad9f:apps/pc/companion/Store.swift 7b5fad9f:apps/pc/companion/Places.swift -->
Par défaut, Oort écrit dans `~/.local/share/io.github.sofianbll.oort-nx.desktop` jusqu’à la 0.6.2 et dans `~/.local/share/app.oortnx.desktop` à partir de la 0.6.3. Si la copie des données échoue, Oort réutilise l’ancien dossier pour ce lancement. Oort peut écrire dans les fichiers de réglages déclarés par un jeu recompilé, mais n’écrit rien chez Steam.

![Réglages › Informations (capturé sous Windows)](../../media/windows/settings-about.fr.webp)

## Envoie
<!-- step sends code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Online.swift 7b5fad9f:apps/pc/src-tauri/src/online.rs -->
Oort ne recherche rien sur tes jeux tant que les informations en ligne sont désactivées. Selon le service, Oort envoie le nom du jeu, son numéro Steam ou ta langue. Le magasin Steam, Wikidata et Wikipédia peuvent voir ton adresse IP quand Oort les contacte.

![La question de l’accueil guidé](../../media/linux/setup-online.fr.webp)
