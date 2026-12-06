---
title: Jouer et revenir
system: mac
topic: play
order: 7
version: 0.5.0-beta.3
minutes: 3
tried: Vérifié par des contrôles automatiques avec des jeux inventés. Ni vrai jeu lancé, ni vrai transfert Drive, ni vraie manette avec cette version.
captures: game-play, missing:session-card, players
---

## Lance
<!-- step play checked 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_store_next_step.py 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_profiles.py -->
Choisis un jeu, puis appuie sur le bouton principal. Il indique la prochaine étape : **Jouer**, **Compiler** ou **Télécharger**. Pendant que le jeu tourne, il affiche **Reprendre**.

![Un jeu inventé, bouton Jouer](../../media/mac/game-play.fr.webp)

## Reviens
<!-- step back code 7b5fad9f:docs/how-it-works/flows.md 7b5fad9f:PLAYER-GUIDE.md -->
Quitte le jeu : Oort revient devant, sauf si tu es passé à une autre app. Sur un jeu compilé récent, Home propose aussi de revenir sans le fermer.

<!-- missing session-card: La fiche de session, avec un jeu inventé. -->

## Jouez à plusieurs
<!-- step together checked 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_players_screen.py 7b5fad9f:apps/mac/OortMac/Views/Players/PlayersScreen.swift -->
L’écran **Joueurs** place jusqu’à huit joueurs. Le jeu en tient compte seulement si sa version compilée le permet.

![L’écran Joueurs](../../media/mac/players.fr.webp)
