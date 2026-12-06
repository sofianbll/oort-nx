---
title: Dépannage
system: linux
topic: troubleshooting
order: 13
version: 0.1.0-alpha.2
minutes: 5
tried: Essayé sur une machine neuve de GitHub (Ubuntu 24.04), avec des jeux inventés et un faux Steam. Jamais sur l’ordinateur d’un joueur.
captures: settings-home, damaged, crash, steam-cancel, online-results, home, settings-about
---

## Il manque un jeu
<!-- step missing checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Companion.swift -->
**Réglages › Accueil › Actualiser la bibliothèque**. Pour une recompilation, vérifie que son dossier contient `recomplauncher.json`.

![Réglages › Accueil (capturé sous Windows)](../../media/windows/settings-home.fr.webp)

## Le jeu est marqué illisible
<!-- step unreadable checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/walk.js -->
Oort dit **Le fichier recomplauncher.json de ce jeu est illisible.** ou **Le fichier recomplauncher.json de ce jeu demande un lanceur plus récent.** Reprends le fichier dans le projet.

![Un jeu inventé abîmé (capturé sous Windows)](../../media/windows/damaged.fr.webp)

## Le jeu s’arrête
<!-- step crash checked 7b5fad9f:apps/pc/src-tauri/src/lib.rs 7b5fad9f:apps/pc/tests/play.js -->
Une fenêtre dit que le jeu s’est arrêté et montre le message qu’il a laissé. **Détails** et **Journal** en disent plus. Vérifie ensuite que le jeu démarre seul, hors d’Oort.

![Le message d’un jeu inventé qui s’arrête (capturé sous Windows)](../../media/windows/crash.fr.webp)

## Steam ne répond pas
<!-- step steam code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/SteamShelf.swift -->
Lis le message : **Steam n’est pas installé sur cet ordinateur.** ou **Steam n’a pas reçu la demande. Réessaie.** Ouvre Steam une fois, puis **Réglages › Accueil › Actualiser la bibliothèque**. Si l’attente dure, regarde la fenêtre de Steam, ou choisis **Annuler**.

![L’attente de Steam, avec Annuler (capturé sous Windows)](../../media/windows/steam-cancel.fr.webp)

## Mauvaise jaquette, ou aucune
<!-- step cover code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Online.swift -->
**Options › Images et informations** : choisis le bon jeu, change le nom, ou prends une image à toi. Sans informations en ligne, un programme n’a que son icône.

![Le choix du bon jeu (capturé sous Windows)](../../media/windows/online-results.fr.webp)

## La manette n’est pas vue
<!-- step pad code 7b5fad9f:apps/pc/src-tauri/src/pad.rs 7b5fad9f:apps/pc/ui/pads.js -->
Appuie sur un bouton avec la fenêtre d’Oort devant, puis débranche et rebranche-la. Pas essayé avec une vraie manette.

![L’accueil avec des jeux inventés](../../media/linux/home.fr.webp)

## Raconte le problème
<!-- step report code 7b5fad9f:SECURITY.md 7b5fad9f:CONTRIBUTING.md -->
[Ouvre un signalement](https://github.com/sofianbll/oort-nx/issues/new/choose) : ce que tu faisais, ce que tu as vu, ta version. N’y joins ni jeu, ni clé, ni sauvegarde.

![Réglages › Informations (capturé sous Windows)](../../media/windows/settings-about.fr.webp)
