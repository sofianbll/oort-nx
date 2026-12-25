---
title: Jouer et revenir
system: linux
topic: play
order: 6
minutes: 3
tried: Essayé sur une machine neuve de GitHub (Ubuntu 24.04), avec des jeux inventés et un faux Steam. Jamais sur l’ordinateur d’un joueur.
captures: launch, back, missing:library-playing, missing:close-first, running
---

## Lance
<!-- step play checked 7b5fad9f:apps/pc/src-tauri/src/lib.rs 7b5fad9f:apps/pc/tests/linux/prove.sh -->
Choisis **Jouer**. Oort affiche le nom du jeu au lancement et se réduit si le jeu reste ouvert. Pour un jeu Steam, Oort attend que Steam le lance.

![L’écran de lancement](../../media/linux/launch.fr.webp)

## Reviens
<!-- step back checked 7b5fad9f:apps/pc/src-tauri/src/lib.rs 7b5fad9f:apps/pc/tests/linux/prove.sh -->
Quitte le jeu pour revenir à Oort. Si **Fiche de session** est activée, Oort affiche **Session terminée** et la durée de ta partie. Si Oort détecte une erreur à la fermeture du jeu, il affiche une fenêtre à la place.

![Oort après la partie](../../media/linux/back.fr.webp)

## Reviens à la bibliothèque pendant une partie
<!-- step library code 9d232f3a:apps/pc/ui/app.js 77b2b4a1:apps/pc/src-tauri/src/lib.rs -->
Affiche la fenêtre d’Oort depuis ton bureau, puis appuie sur **B** : la bibliothèque s’ouvre sur le jeu en cours. Choisis **Reprendre** pour y retourner ; sous Wayland, ou si Oort ne trouve pas la fenêtre du jeu, Oort se réduit. Le mode jeu du Steam Deck n’a pas **Reprendre** : change de fenêtre avec le bouton Steam.

<!-- missing library-playing: La bibliothèque avec le jeu en cours repéré, Reprendre et Fermer le jeu. -->

## Ferme d’abord le jeu
<!-- step first code 9d232f3a:apps/pc/ui/app.js 77b2b4a1:apps/pc/src-tauri/src/lib.rs -->
Ferme le jeu en cours avant d’en lancer un autre, de quitter Oort ou de changer de profil. Fais de même avant de désactiver Steam, ou de retirer ce jeu ou son dossier. Si le lanceur du jeu se ferme après avoir passé la main à un autre programme, Oort peut croire la partie terminée alors que tu joues encore.

<!-- missing close-first: Oort qui demande de fermer d’abord le jeu en cours. -->

## Ferme un jeu bloqué
<!-- step close checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/play.js -->
Dans Oort, choisis et confirme **Fermer le jeu** après quatre secondes, au risque de perdre ta progression non enregistrée. Tant qu’Oort attend le démarrage du jeu Steam, **Annuler** arrête l’attente sans confirmation. Le bouton **Home** ne rouvre pas Oort depuis le jeu.

![Le bouton Fermer le jeu (capturé sous Windows)](../../media/windows/running.fr.webp)
