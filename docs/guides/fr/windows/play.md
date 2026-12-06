---
title: Jouer et revenir
system: windows
topic: play
order: 6
version: 0.1.0-alpha.2
minutes: 3
tried: Essayé sur une machine neuve de GitHub, avec des jeux inventés, un faux Steam et de faux services. Un joueur a lancé un jeu sur son PC avec l’alpha.1, pas encore avec celle-ci.
captures: launch, session-card, running
---

## Lance
<!-- step play checked 7b5fad9f:apps/pc/src-tauri/src/lib.rs 7b5fad9f:apps/pc/tests/windows/prove.ps1 -->
Choisis **Jouer**. L’écran montre le jeu, puis Oort se réduit. Si le jeu passe par Steam, Oort attend que Steam le lance.

![L’écran de lancement](../../media/windows/launch.fr.webp)

## Reviens
<!-- step back checked 7b5fad9f:apps/pc/src-tauri/src/lib.rs 7b5fad9f:apps/pc/tests/windows/prove.ps1 -->
Quitte le jeu comme d’habitude : Oort revient devant. Quand **Fiche de session** est activée, il affiche **Session terminée** et le temps de ta partie ; si le jeu s’est arrêté sur une erreur, une fenêtre le dit à la place.

![La fiche de session, en haut à droite](../../media/windows/session-card.fr.webp)

## Ferme un jeu bloqué
<!-- step close checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/play.js -->
Reviens à la fenêtre d’Oort : **Fermer le jeu** apparaît au bout de quatre secondes, puis demande de confirmer ; ce qui n’est pas enregistré dans le jeu est perdu. Tant que Steam prépare le jeu, le bouton s’appelle **Annuler** et ne demande rien. Le bouton Home n’est pas encore pris en charge en jeu.

![Le bouton Fermer le jeu](../../media/windows/running.fr.webp)
