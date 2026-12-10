---
title: Ce qu’Oort lit, écrit et envoie
system: windows
topic: data
order: 14
minutes: 2
tried: Essayé sur une machine neuve de GitHub, avec des jeux inventés, un faux Steam et de faux services. Un joueur a lancé un jeu sur son PC avec l’alpha.1, pas encore avec celle-ci.
captures: settings-integrations, settings-about, setup-online
---

## Lit
<!-- step reads code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/SteamShelf.swift 7b5fad9f:apps/pc/companion/ProgramFile.swift -->
Oort lit les dossiers et les programmes que tu ajoutes. Il cherche aussi le nom et l’icône des programmes. Si Steam est activé, il lit ses listes de jeux installés et ses images, sans lire ton compte ni tes sauvegardes.

![Réglages › Intégrations](../../media/windows/settings-integrations.fr.webp)

## Écrit
<!-- step writes code 7b5fad9f:apps/pc/companion/Store.swift 7b5fad9f:apps/pc/companion/Places.swift -->
Par défaut, Oort écrit dans `%LOCALAPPDATA%\io.github.sofianbll.oort-nx.desktop` jusqu’à la 0.6.2 et dans `%LOCALAPPDATA%\app.oortnx.desktop` à partir de la 0.6.3. Si la copie des données échoue, Oort réutilise l’ancien dossier pour ce lancement. Oort peut aussi écrire dans les fichiers de réglages qu’un jeu recompilé déclare, mais n’écrit rien chez Steam.

![Réglages › Informations](../../media/windows/settings-about.fr.webp)

## Envoie
<!-- step sends code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Online.swift 7b5fad9f:apps/pc/src-tauri/src/online.rs -->
La recherche d’informations ne fait aucune requête tant qu’elle est désactivée. Sinon, selon le service, elle utilise le nom du jeu, son numéro Steam ou ta langue. Le magasin Steam, Wikidata et Wikipédia peuvent voir ton adresse IP quand Oort les contacte.

![La question de l’accueil guidé](../../media/windows/setup-online.fr.webp)
