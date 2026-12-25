---
title: Jouer et revenir
system: linux
topic: play
order: 6
minutes: 3
tried: Essayé sur une machine neuve de GitHub (Ubuntu 24.04), avec des jeux inventés et un faux Steam. Jamais sur l’ordinateur d’un joueur.
captures: launch, back, running
---

## Lance
<!-- step play checked 7b5fad9f:apps/pc/src-tauri/src/lib.rs 7b5fad9f:apps/pc/tests/linux/prove.sh -->
Choisis **Jouer**. Oort affiche le nom du jeu au lancement et se réduit si le jeu reste ouvert. Pour un jeu Steam, Oort attend que Steam le lance.

![L’écran de lancement](../../media/linux/launch.fr.webp)

## Reviens
<!-- step back checked 7b5fad9f:apps/pc/src-tauri/src/lib.rs 7b5fad9f:apps/pc/tests/linux/prove.sh -->
Quitte le jeu pour revenir à Oort. Si **Fiche de session** est activée, Oort affiche **Session terminée** et la durée de ta partie. Si Oort détecte une erreur à la fermeture du jeu, il affiche une fenêtre à la place.

![Oort après la partie](../../media/linux/back.fr.webp)

## Ferme un jeu bloqué
<!-- step close checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/play.js -->
Dans Oort, choisis et confirme **Fermer le jeu** après quatre secondes, au risque de perdre ta progression non enregistrée. Tant qu’Oort attend le démarrage du jeu Steam, **Annuler** arrête l’attente sans confirmation. Le bouton **Home** ne rouvre pas Oort depuis le jeu.

![Le bouton Fermer le jeu (capturé sous Windows)](../../media/windows/running.fr.webp)
