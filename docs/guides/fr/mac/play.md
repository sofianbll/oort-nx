---
title: Jouer et revenir
system: mac
topic: play
order: 7
minutes: 3
tried: Vérifié par des contrôles automatiques avec des jeux inventés. Ni vrai jeu lancé, ni vrai transfert Drive, ni vraie manette avec cette version.
captures: game-play, missing:session-card, players
---

## Lance
<!-- step play checked 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_store_next_step.py 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_profiles.py -->
Choisis un jeu, puis appuie sur le bouton principal. Pour un jeu Switch, ce bouton peut proposer **Jouer**, **Compiler** ou un téléchargement. Il affiche **Reprendre** quand Oort détecte que le jeu tourne.

![Un jeu inventé, bouton Jouer](../../media/mac/game-play.fr.webp)

## Reviens
<!-- step back code 7b5fad9f:docs/how-it-works/flows.md 7b5fad9f:PLAYER-GUIDE.md -->
Quitte le jeu Switch ; Oort revient devant sauf si tu es dans une autre app ou si un autre jeu de ta bibliothèque tourne. Même règle pour un jeu Steam lancé depuis Oort. Si ton jeu compilé propose un menu via **Home**, utilise-le pour revenir sans fermer le jeu.

<!-- missing session-card: La fiche de session, avec un jeu inventé. -->

## Jouez à plusieurs
<!-- step together checked 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_players_screen.py 7b5fad9f:apps/mac/OortMac/Views/Players/PlayersScreen.swift -->
Allume une manette pour ajouter un joueur, jusqu’à huit. L’écran **Joueurs** montre qui joue avec chacune ; choisis une carte pour changer de joueur.

![L’écran Joueurs](../../media/mac/players.fr.webp)
