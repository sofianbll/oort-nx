---
title: Ajouter un jeu Switch à compiler
system: mac
topic: add-switch
order: 3
version: 0.5.0-beta.3
minutes: 15
tried: Vérifié par des contrôles automatiques avec des jeux inventés. Ni vrai jeu lancé, ni vrai transfert Drive, ni vraie manette avec cette version.
captures: tools, settings-engine, add-menu, missing:add-review, game-build
---

## Ce qu’il te faut
<!-- step needs code 7b5fad9f:PLAYER-GUIDE.md 7b5fad9f:README.fr.md -->
Tes propres fichiers de jeu, ton `prod.keys`, et le droit de t’en servir. Oort ne fournit ni jeu, ni clé, ni firmware. Compiler demande aussi Xcode 27.2 ou plus récent, le compilateur Metal attendu et macOS 26.6.

![Les outils de compilation ; les clés montrées sont un fichier inventé refusé](../../media/mac/tools.fr.webp)

## Prépare les outils
<!-- step tools code 7b5fad9f:apps/mac/OortMac/Views/Setup/SetupCheckView.swift 7b5fad9f:PLAYER-GUIDE.md -->
**Réglages › Switch › Moteur › Ouvrir la configuration** montre ce qui manque. Chaque installation demande ton accord et montre sa destination.

![Réglages › Switch › Moteur](../../media/mac/settings-engine.fr.webp)

## Choisis les fichiers
<!-- step choose code 7b5fad9f:apps/mac/OortMac/Views/AddGame/AddGameView.swift 7b5fad9f:apps/mac/OortMac/Views/AddGame/AddGameRows.swift -->
**Ajouter un jeu…**, ou ⌘N, puis tes fichiers NSP, XCI, NSZ, XCZ ou NUP. Ils restent à leur place.

![Le menu Bibliothèque du centre de contrôle](../../media/mac/add-menu.fr.webp)

## Vérifie
<!-- step review code 7b5fad9f:apps/mac/OortMac/Views/AddGame/AddGameView.swift 7b5fad9f:PLAYER-GUIDE.md -->
Regarde le jeu, la mise à jour, les DLC, la destination et la place. **Ajouter uniquement à la bibliothèque** garde le jeu pour plus tard.

<!-- missing add-review: L’étape « Vérification » avec un jeu inventé. -->

## Compile
<!-- step build code 7b5fad9f:apps/mac/OortMac/Views/AddGame/AddGameStepThreeView.swift 7b5fad9f:PLAYER-GUIDE.md -->
**Ajouter et compiler** lance le moteur, ou rejoint la file pendant qu’un autre jeu se compile ; tu peux fermer l’écran, il continue. Le temps dépend du jeu et du Mac. Aucun vrai jeu n’a été compilé avec cette version.

![Un jeu inventé, bouton Compiler](../../media/mac/game-build.fr.webp)
