---
title: Manette et clavier
system: mac
topic: controls
order: 8
minutes: 4
tried: Vérifié par des contrôles automatiques avec des jeux inventés. Ni vrai jeu lancé, ni vrai transfert Drive, ni vraie manette avec cette version.
captures: hints-keyboard, settings-controllers, all-controllers, all-controllers, settings-controllers
---

## Les touches utiles
<!-- step keys checked 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_keymap_screens.py 7b5fad9f:docs/how-it-works/keymap.md -->
Les rappels apparaissent dans la bibliothèque.

| Action | Xbox | Switch | PlayStation | Clavier |
|---|---|---|---|---|
| Jouer, choisir | **A** | **A** | **Croix** | **Entrée** |
| Retour | **B** | **B** | **Rond** | **Échap** |
| Détails | **X** | **X** | **Carré** | **X** |
| Rechercher | **Y** | **Y** | **Triangle** | **⌘F** |
| Options du jeu | **Menu** | **+** | **Options** | **Y** |
| Changer de vue (grille ou à la une) | **View** | **−** | **Pavé tactile** | **V** |
| Onglet précédent, suivant | **LB** / **RB** | **L** / **R** | **L1** / **R1** | **Q** / **E** |
| Ouvrir le menu de tri | Appui sur le stick droit | Appui sur le stick droit | **R3** | **S**, ou **F3** si macOS le permet |
| Centre de contrôle | Maintenir **Menu** | Maintenir **+** | Maintenir **Options** | **⇧⌘K** |
| Réglages | Maintenir **Xbox** | Maintenir **Home** | Maintenir **PS** | **⌘,** |

![Les rappels du clavier dans la bibliothèque](../../media/mac/hints-keyboard.fr.webp)

## Deux dispositions
<!-- step layout code 7b5fad9f:docs/how-it-works/keymap.md 7b5fad9f:core/OortLibrary/Settings/SettingsCatalog.swift -->
Ce tableau est la disposition **Oort**. Un ancien profil sans choix de disposition utilise **Arcane**, où tu maintiens **Menu** pour ouvrir les réglages. Change de disposition dans **Réglages › Manettes › Disposition**.

![Réglages › Manettes](../../media/mac/settings-controllers.fr.webp)

## Plusieurs manettes, un seul personnage
<!-- step one-player checked d822c152:apps/mac/Tests/CatalogAppChecks/run_players_screen.py d822c152:apps/mac/OortMac/Views/Settings/SettingsControllersSection.swift -->
Dans **Réglages › Manettes**, allume **Toutes les manettes sur le joueur 1**. Toutes les manettes jouent alors pour le joueur 1. L’interrupteur est éteint au départ.

![L’interrupteur « Toutes les manettes sur le joueur 1 » dans Réglages › Manettes](../../media/mac/all-controllers.fr.webp)

## Le bouton Home
<!-- step home code 340ffb15:docs/how-it-works/keymap.md 7b5fad9f:apps/mac/OortMac/Views/Settings/SettingsControllersSection.swift 340ffb15:apps/mac/OortMac/Models/GamepadType.swift -->
Si macOS réserve **Home**, Oort t’en informe une fois, puis chaque fois que macOS lui reprend ce bouton. Dans **Réglages › Manettes**, repère **Substitutions du bouton principal**. Sur macOS 27 ou plus récent, la ligne propose **Ouvrir Réglages Système** si la manette active a un bouton **Home**.

![La ligne « Substitutions du bouton principal » dans Réglages › Manettes](../../media/mac/all-controllers.fr.webp)

## Essaie ta manette
<!-- step see checked 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_controller_identity.py 7b5fad9f:apps/mac/OortMac/Views/OortUI/OortControllerView.swift -->
Dans **Réglages › Manettes**, elle se dessine en points et allume ce que tu presses. Pas essayé avec une vraie manette dans cette version.

![Réglages › Manettes](../../media/mac/settings-controllers.fr.webp)
