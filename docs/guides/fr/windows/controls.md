---
title: Manette et clavier
system: windows
topic: controls
order: 7
version: 0.1.0-alpha.2
minutes: 4
tried: Essayé sur une machine neuve de GitHub, avec des jeux inventés, un faux Steam et de faux services. Un joueur a lancé un jeu sur son PC avec l’alpha.1, pas encore avec celle-ci.
captures: home, prompts-playstation, search-pad, settings-controllers
---

## Les touches utiles
<!-- step keys checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/pad.js -->
Les rappels sont en bas de l’écran.

| Action | Xbox | Clavier |
|---|---|---|
| Jouer, choisir | A | Entrée |
| Retour | B | Échap |
| Détails | X | X |
| Rechercher | Y | Y ou Ctrl F |
| Grille ou à la une | View | V |
| Changer d’onglet | LB / RB | Q / E |
| Trier | Stick droit | F3 |
| Options | Menu | M ou Ctrl O |
| Réglages | Maintenir Home | Ctrl , |
| Plein écran | | F11 |

![L’accueil avec des jeux inventés](../../media/windows/home.fr.webp)

## Ta manette
<!-- step prompts checked 7b5fad9f:apps/pc/ui/pads.js 7b5fad9f:apps/pc/tests/pad.js -->
Son nom s’affiche en haut à gauche et les rappels prennent ses boutons : Xbox, PlayStation ou Nintendo. Vérifié avec des manettes simulées, pas encore avec une vraie.

![Les rappels PlayStation](../../media/windows/prompts-playstation.fr.webp)

## Écrire à la manette
<!-- step type checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/pad.js -->
La recherche ouvre un clavier à l’écran. **X** efface.

![Le clavier à l’écran](../../media/windows/search-pad.fr.webp)

## Changer les noms des boutons
<!-- step change checked 7b5fad9f:apps/pc/companion/SettingRows.swift -->
**Réglages › Manettes › Noms des boutons**. Changer les touches d’un jeu se fait dans le jeu.

![Réglages › Manettes](../../media/windows/settings-controllers.fr.webp)
