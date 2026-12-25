---
title: Dépannage
system: linux
topic: troubleshooting
order: 13
minutes: 5
tried: Essayé sur une machine neuve de GitHub (Ubuntu 24.04), avec des jeux inventés et un faux Steam. Jamais sur l’ordinateur d’un joueur.
captures: settings-home, damaged, crash, steam-cancel, online-results, home, settings-about
---

## Il manque un jeu
<!-- step missing checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Companion.swift -->
Choisis **Réglages › Accueil › Actualiser la bibliothèque**. Pour un jeu recompilé, vérifie qu’un fichier `recomplauncher.json` le déclare.

![Réglages › Accueil (capturé sous Windows)](../../media/windows/settings-home.fr.webp)

## Le jeu est marqué illisible
<!-- step unreadable checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/walk.js -->
Si Oort dit **Le fichier recomplauncher.json de ce jeu est illisible.**, reprends le fichier dans le projet. S’il dit **Le fichier recomplauncher.json de ce jeu demande un lanceur plus récent.**, vérifie la version requise par le projet.

![Un jeu inventé abîmé (capturé sous Windows)](../../media/windows/damaged.fr.webp)

## Le jeu s’arrête
<!-- step crash checked 7b5fad9f:apps/pc/src-tauri/src/lib.rs 7b5fad9f:apps/pc/tests/play.js -->
Si Oort détecte l’erreur, une fenêtre affiche le message du jeu s’il en a laissé un. Ouvre **Détails** ou **Journal** pour en savoir plus. Vérifie ensuite que le jeu démarre seul, hors d’Oort.

![Le message d’un jeu inventé qui s’arrête (capturé sous Windows)](../../media/windows/crash.fr.webp)

## Steam ne répond pas
<!-- step steam code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/SteamShelf.swift -->
Si Oort affiche **Steam n’est pas installé sur cet ordinateur.**, ouvre Steam. Choisis ensuite **Réglages › Accueil › Actualiser la bibliothèque**. Si l’attente dure, regarde la fenêtre de Steam ou choisis **Annuler**.

![L’attente de Steam, avec Annuler (capturé sous Windows)](../../media/windows/steam-cancel.fr.webp)

## Mauvaise jaquette, ou aucune
<!-- step cover code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Online.swift -->
Dans **Options › Tous les réglages › Fiche et images**, choisis le bon jeu si la recherche en ligne est activée, ou ajoute une image à toi. Pour un programme, tu peux aussi modifier **Nom**.

![Le choix du bon jeu (capturé sous Windows)](../../media/windows/online-results.fr.webp)

## La manette n’est pas vue
<!-- step pad code 7b5fad9f:apps/pc/src-tauri/src/pad.rs 7b5fad9f:apps/pc/ui/pads.js -->
Appuie sur un bouton de la manette dans Oort. Si elle reste invisible, débranche-la et rebranche-la. L’essai utilise des manettes simulées.

![L’accueil avec des jeux inventés](../../media/linux/home.fr.webp)

## Raconte le problème
<!-- step report code 7b5fad9f:SECURITY.md 7b5fad9f:CONTRIBUTING.md -->
[Ouvre un signalement](https://github.com/sofianbll/oort-nx/issues/new/choose). Indique ce que tu faisais, ce que tu as vu et ta version. N’y joins ni jeu, ni clé, ni sauvegarde.

![Réglages › Informations, version 0.6.2 (capturé sous Windows)](../../media/windows/settings-about.fr.webp)
