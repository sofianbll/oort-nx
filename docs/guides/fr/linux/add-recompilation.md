---
title: Ajouter une recompilation
system: linux
topic: add-recompilation
order: 4
minutes: 5
tried: Essayé sur une machine neuve de GitHub (Ubuntu 24.04), avec des jeux inventés et un faux Steam. Jamais sur l’ordinateur d’un joueur.
captures: folder-picker, needs-files, file-chosen, prepare
---

## Choisis le dossier
<!-- step folder checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Manifest.swift -->
Ouvre **Ajouter un jeu**, la tuile au signe +. Choisis **Un dossier de jeux**, puis le dossier à parcourir. Oort y cherche les fichiers `recomplauncher.json`.

![Le choix d’un dossier (capturé sous Windows)](../../media/windows/folder-picker.fr.webp)

## Regarde ce qui manque
<!-- step needs checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/walk.js -->
Si le jeu attend un fichier à sélectionner, son bouton affiche **Choisir des fichiers**. S’il attend un fichier à copier dans son dossier, choisis **Ouvrir le dossier**.

![Un jeu inventé qui demande un fichier (capturé sous Windows)](../../media/windows/needs-files.fr.webp)

## Donne ta copie
<!-- step files checked 7b5fad9f:apps/pc/companion/Companion.swift 7b5fad9f:apps/pc/tests/play.js -->
Sur la page du jeu, dans **Fichiers**, choisis ta copie. Oort retient seulement où elle est, sans la copier.

![La fiche, fichier choisi (capturé sous Windows)](../../media/windows/file-chosen.fr.webp)

## Prépare-le si besoin
<!-- step prepare checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/play.js -->
Dans la bibliothèque, **Préparer** ouvre la fiche du jeu. Sur la fiche, choisis **Préparer** pour lancer l’étape prévue par le projet. Si Oort te demande de copier un fichier dans le dossier du jeu, fais-le avant de préparer le jeu.

![L’étape Préparer (capturé sous Windows)](../../media/windows/prepare.fr.webp)
