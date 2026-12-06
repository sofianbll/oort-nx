---
title: Jouer et revenir
system: linux
topic: play
order: 6
version: 0.1.0-alpha.2
minutes: 3
tried: Essayé sur une machine neuve de GitHub (Ubuntu 24.04), avec des jeux inventés et un faux Steam. Jamais sur l’ordinateur d’un joueur.
captures: launch, back, running
---

## Lance
<!-- step play checked 7b5fad9f:apps/pc/src-tauri/src/lib.rs 7b5fad9f:apps/pc/tests/linux/prove.sh -->
Choisis **Jouer**. L’écran montre le jeu, puis Oort se réduit. Si le jeu passe par Steam, Oort attend que Steam le lance.

![L’écran de lancement](../../media/linux/launch.fr.webp)

## Reviens
<!-- step back checked 7b5fad9f:apps/pc/src-tauri/src/lib.rs 7b5fad9f:apps/pc/tests/linux/prove.sh -->
Quitte le jeu comme d’habitude : Oort revient devant. Quand **Fiche de session** est activée, il affiche **Session terminée** et le temps de ta partie ; si le jeu s’est arrêté sur une erreur, une fenêtre le dit à la place.

![Oort après la partie](../../media/linux/back.fr.webp)

## Ferme un jeu bloqué
<!-- step close checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/play.js -->
Reviens à la fenêtre d’Oort : **Fermer le jeu** apparaît au bout de quatre secondes, puis demande de confirmer ; ce qui n’est pas enregistré dans le jeu est perdu. Tant que Steam prépare le jeu, le bouton s’appelle **Annuler** et ne demande rien. Le bouton Home n’est pas encore pris en charge en jeu.

![Le bouton Fermer le jeu (capturé sous Windows)](../../media/windows/running.fr.webp)
