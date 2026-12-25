---
title: Jouer et revenir
system: windows
topic: play
order: 6
minutes: 3
tried: Essayé sur une machine neuve de GitHub, avec des jeux inventés, un faux Steam et de faux services. Un joueur a lancé un jeu sur son PC avec l’alpha.1, pas encore avec celle-ci.
captures: launch, session-card, missing:library-playing, missing:close-first, running
---

## Lance
<!-- step play checked 7b5fad9f:apps/pc/src-tauri/src/lib.rs 7b5fad9f:apps/pc/tests/windows/prove.ps1 -->
Choisis **Jouer**. Oort affiche le nom du jeu au lancement et se réduit si le jeu reste ouvert. Pour un jeu Steam, Oort attend que Steam le lance.

![L’écran de lancement](../../media/windows/launch.fr.webp)

## Reviens
<!-- step back checked 7b5fad9f:apps/pc/src-tauri/src/lib.rs 7b5fad9f:apps/pc/tests/windows/prove.ps1 -->
Quitte le jeu pour revenir à Oort. Si **Fiche de session** est activée, Oort affiche **Session terminée** et le temps de jeu. Pour un lancement hors Steam, une erreur détectée remplace la fiche par un message.

![La fiche de session](../../media/windows/session-card.fr.webp)

## Reviens à la bibliothèque pendant une partie
<!-- step library code 9d232f3a:apps/pc/ui/app.js 77b2b4a1:apps/pc/src-tauri/src/lib.rs -->
Affiche la fenêtre d’Oort depuis la barre des tâches, puis appuie sur **B** : la bibliothèque s’ouvre sur le jeu en cours. Choisis **Reprendre** pour y retourner. Si Oort ne trouve pas la fenêtre du jeu, Oort se réduit.

<!-- missing library-playing: La bibliothèque avec le jeu en cours repéré, Reprendre et Fermer le jeu. -->

## Ferme d’abord le jeu
<!-- step first code 9d232f3a:apps/pc/ui/app.js 77b2b4a1:apps/pc/src-tauri/src/lib.rs -->
Ferme le jeu en cours avant d’en lancer un autre, de quitter Oort ou de changer de profil. Fais de même avant de désactiver Steam, ou de retirer ce jeu ou son dossier. Si le lanceur du jeu se ferme après avoir passé la main à un autre programme, Oort peut croire la partie terminée alors que tu joues encore.

<!-- missing close-first: Oort qui demande de fermer d’abord le jeu en cours. -->

## Ferme un jeu bloqué
<!-- step close checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/play.js -->
Dans Oort, choisis **Fermer le jeu** après quatre secondes, puis confirme au risque de perdre ta progression non enregistrée. Si Oort attend encore le démarrage via Steam, choisis **Annuler** sans confirmation. Le bouton **Home** ne rouvre pas Oort depuis le jeu.

![Le bouton Fermer le jeu](../../media/windows/running.fr.webp)
