---
title: Jouer et revenir
system: mac
topic: play
order: 7
minutes: 4
tried: Vérifié par des contrôles automatiques avec des jeux inventés. Ni vrai jeu lancé, ni vrai transfert Drive, ni vraie manette avec cette version.
captures: game-play, missing:session-card, who-is-playing, players, who-plays
---

## Lance
<!-- step play checked 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_store_next_step.py 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_profiles.py -->
Choisis un jeu, puis appuie sur le bouton principal. Pour un jeu Switch, ce bouton peut proposer **Jouer**, **Compiler** ou un téléchargement. Il affiche **Reprendre** quand Oort détecte que le jeu tourne.

![Un jeu inventé, bouton Jouer](../../media/mac/game-play.fr.webp)

## Reviens
<!-- step back code 7b5fad9f:docs/how-it-works/flows.md 7b5fad9f:PLAYER-GUIDE.md -->
Quitte le jeu Switch ; Oort revient devant sauf si tu es dans une autre app ou si un autre jeu de ta bibliothèque tourne. Même règle pour un jeu Steam lancé depuis Oort. Si ton jeu compilé propose un menu via **Home**, utilise-le pour revenir sans fermer le jeu.

<!-- missing session-card: La fiche de session, avec un jeu inventé. -->

## Dis qui tient une manette
<!-- step who checked d822c152:apps/mac/Tests/CatalogAppChecks/run_controller_question.py d822c152:core/OortLibrary/Players/ControllerWelcome.swift -->
Dès la deuxième manette, Oort demande **Qui joue avec cette manette ?** quand tu en allumes une. Choisis un profil, **Nouveau profil** ou **Invité** ; le numéro sous un nom est celui que cette personne aura. Choisis-toi pour changer de manette, ou **Plus tard** pour ne rien changer.

![La question « Qui joue avec cette manette ? », avec des profils inventés](../../media/mac/who-is-playing.fr.webp)

## Jouez à plusieurs
<!-- step together checked d822c152:apps/mac/Tests/CatalogAppChecks/run_players_screen.py d822c152:apps/mac/OortMac/Views/Players/PlayersScreen.swift -->
Allume une manette pour ajouter un joueur, jusqu’à huit. L’écran **Joueurs** montre qui joue avec chacune ; choisis une carte pour changer de joueur.

![L’écran Joueurs](../../media/mac/players.fr.webp)

## Lancez un jeu Switch à plusieurs
<!-- step press-first code d822c152:engines/nxnative/NxnativeAdapter/Launch/PlayersLaunch.swift d822c152:apps/mac/OortMac/Views/Launch/PlayersBeforePlayCard.swift -->
À deux joueurs ou plus, **Qui joue à… ?** s’ouvre avant le jeu et demande au joueur 1 d’appuyer en premier dans le jeu. Dans le jeu, le premier qui appuie est joueur 1, même si Oort affiche un autre numéro. Nous l’avons lu dans le code du moteur, pas essayé en jeu.

![La carte « Qui joue à… ? » avant un jeu Switch inventé, à deux joueurs](../../media/mac/who-plays.fr.webp)
