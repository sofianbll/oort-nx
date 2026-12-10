---
title: Ajouter tes jeux Steam
system: linux
topic: add-steam
order: 5
minutes: 2
tried: Essayé sur une machine neuve de GitHub (Ubuntu 24.04), avec des jeux inventés et un faux Steam. Jamais sur l’ordinateur d’un joueur.
captures: setup-games, steam-shelf, steam-waiting, steam-back
---

## Active Steam
<!-- step on checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/linux/prove.sh 7b5fad9f:apps/pc/companion/SteamShelf.swift -->
Dans les premiers pas, sur **Où sont tes jeux ?**, laisse **Steam** activé s’il a été détecté. Plus tard, ouvre **Ajouter un jeu** puis **Steam** s’il est proposé, ou **Réglages › Intégrations › Toutes les intégrations › Steam**. Oort lit les listes de jeux installés dans les bibliothèques déclarées par Steam sans y écrire.

![Steam, avec cinq jeux inventés](../../media/linux/setup-games.fr.webp)

## Retrouve-les
<!-- step shelf checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/linux/prove.sh -->
Oort peut reprendre les images que Steam garde déjà sur ton ordinateur. Il écarte les outils, les bandes-son et les téléchargements incomplets qu’il reconnaît. Le dossier du jeu doit être présent.

![Un jeu Steam inventé dans la bibliothèque](../../media/linux/steam-shelf.fr.webp)

## Joue
<!-- step play checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/linux/prove.sh 7b5fad9f:apps/pc/src-tauri/src/steam.rs -->
Choisis **Jouer** pour demander à Steam de lancer le jeu. Oort attend son démarrage, même si Steam le met à jour. Si Oort attend encore après quatre secondes, choisis **Annuler** pour arrêter l’attente.

![L’attente du lancement par Steam (capturé sous Windows)](../../media/windows/steam-waiting.fr.webp)

## Reviens
<!-- step back checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/linux/prove.sh -->
Quitte le jeu. Oort revient et enregistre le temps joué. L’essai utilise un faux Steam, sans Proton.

![Oort après la partie](../../media/linux/steam-back.fr.webp)
