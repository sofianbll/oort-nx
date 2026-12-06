---
title: Ajouter tes jeux Steam
system: linux
topic: add-steam
order: 5
version: 0.1.0-alpha.2
minutes: 2
tried: Essayé sur une machine neuve de GitHub (Ubuntu 24.04), avec des jeux inventés et un faux Steam. Jamais sur l’ordinateur d’un joueur.
captures: setup-games, steam-shelf, steam-waiting, steam-back
---

## Active Steam
<!-- step on checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/linux/prove.sh 7b5fad9f:apps/pc/companion/SteamShelf.swift -->
Dans les premiers pas, sur **Où sont tes jeux ?**, laisse **Steam** activé. Plus tard, choisis **Ajouter un jeu** (la tuile **+**), puis **Steam** s’il est proposé, ou ouvre **Réglages › Intégrations › Toutes les intégrations › Steam**. Oort lit les jeux installés, sur tous les disques, et n’écrit rien chez Steam.

![Steam, avec cinq jeux inventés](../../media/linux/setup-games.fr.webp)

## Retrouve-les
<!-- step shelf checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/linux/prove.sh -->
Leurs images sont celles que Steam garde déjà sur ton ordinateur. Les outils et les bandes-son sont laissés de côté ; un jeu doit être entièrement téléchargé.

![Un jeu Steam inventé dans la bibliothèque](../../media/linux/steam-shelf.fr.webp)

## Joue
<!-- step play checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/linux/prove.sh 7b5fad9f:apps/pc/src-tauri/src/steam.rs -->
**Jouer** demande le jeu à Steam, qui le lance. S’il le met d’abord à jour, Oort attend, et au bout de quelques secondes **Annuler** apparaît pour arrêter l’attente.

![L’attente du lancement par Steam (capturé sous Windows)](../../media/windows/steam-waiting.fr.webp)

## Reviens
<!-- step back checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/linux/prove.sh -->
Quitte le jeu : Oort revient et compte le temps. Vérifié avec un faux Steam, jamais avec le vrai, ni avec Proton.

![Oort après la partie](../../media/linux/steam-back.fr.webp)
