---
title: Ajouter un programme ou un émulateur
system: linux
topic: add-program
order: 3
version: 0.1.0-alpha.2
minutes: 3
tried: Essayé sur une machine neuve de GitHub (Ubuntu 24.04), avec des jeux inventés et un faux Steam. Jamais sur l’ordinateur d’un joueur.
captures: add, program-filled, program-icon
---

## Ouvre Ajouter un jeu
<!-- step add checked 7b5fad9f:apps/pc/ui/app.js -->
Choisis **Ajouter un jeu**, la tuile **+**, puis **Un programme**.

![La page Ajouter un jeu (capturé sous Windows)](../../media/windows/add.fr.webp)

## Choisis le fichier
<!-- step program code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/ProgramFile.swift -->
**Programme** est le fichier à lancer, ou son entrée de menu. Pour un émulateur, **Fichier du jeu** est le jeu qu’il doit ouvrir.

![Un programme inventé, son nom proposé (capturé sous Windows)](../../media/windows/program-filled.fr.webp)

## Ajoute-le
<!-- step finish code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Companion+Own.swift -->
Son nom et son icône arrivent seuls, lus dans son fichier. Change le nom si tu veux, puis **Ajouter à la bibliothèque**.

![Le programme inventé dans la bibliothèque, avec son icône (capturé sous Windows)](../../media/windows/program-icon.fr.webp)
