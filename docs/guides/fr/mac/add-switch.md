---
title: Ajouter un jeu Switch à compiler
system: mac
topic: add-switch
order: 3
minutes: 15
tried: Vérifié par des contrôles automatiques avec des jeux inventés. Ni vrai jeu lancé, ni vrai transfert Drive, ni vraie manette avec cette version.
captures: tools, settings-engine, add-menu, missing:add-review, game-build
---

## Ce qu’il te faut
<!-- step needs code 7b5fad9f:PLAYER-GUIDE.md 7b5fad9f:README.fr.md -->
Utilise tes propres fichiers de jeu avec le droit de t’en servir, et ton `prod.keys` si le format l’exige. Oort ne fournit ni jeu, ni clé, ni firmware. Pour compiler, il te faut nxnative, Xcode 27.2 ou plus récent, le compilateur Metal attendu et macOS 26.6 ou plus récent.

![Les outils de compilation ; les clés montrées sont un fichier inventé refusé](../../media/mac/tools.fr.webp)

## Prépare les outils
<!-- step tools code 7b5fad9f:apps/mac/OortMac/Views/Setup/SetupCheckView.swift 7b5fad9f:PLAYER-GUIDE.md -->
Dans **Réglages › Switch › Moteur**, choisis **Ouvrir la configuration** pour voir ce qui manque. Oort indique le dossier concerné et demande ton accord avant de préparer nxnative ou de télécharger le compilateur Metal.

![Réglages › Switch › Moteur](../../media/mac/settings-engine.fr.webp)

- installe l’application Xcode complète depuis le [Mac App Store](https://apps.apple.com/app/xcode/id497799835). Ouvre-la une première fois et termine les étapes proposées
- facultatif : si **External Agent Access** s’affiche et que tu n’utilises pas d’agents externes, choisis **Never**. Cet [accès](https://developer.apple.com/documentation/xcode/giving-external-agents-access-to-xcode) est indépendant de Metal
- si **Additional Components** s’affiche au premier lancement, sélectionne **Metal Toolchain**, puis **Install**
- sinon, vérifie l’état de **Metal Toolchain** dans **Xcode › Settings › Components › Other Components** et choisis **Get** si le composant manque
- retourne dans la configuration d’Oort et vérifie que la carte **Compilateur Metal** indique **Prêt**

La carte **Xcode** peut indiquer **Prêt** alors que Metal manque. La carte **Moteur nxnative** concerne le moteur d’Oort, distinct des outils Apple.

Pour le détail, suis les [instructions d’Apple pour les composants Xcode](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components).

## Choisis les fichiers
<!-- step choose code 7b5fad9f:apps/mac/OortMac/Views/AddGame/AddGameView.swift 7b5fad9f:apps/mac/OortMac/Views/AddGame/AddGameRows.swift -->
Ouvre **Ajouter un jeu** dans le centre de contrôle ou utilise ⌘N, puis choisis **Choisir les fichiers du jeu**. Sélectionne tes fichiers NSP, XCI, NSZ ou XCZ, ou un seul NUP Switch 2. Ils restent à leur place.

![Le menu Bibliothèque du centre de contrôle](../../media/mac/add-menu.fr.webp)

## Vérifie
<!-- step review code 7b5fad9f:apps/mac/OortMac/Views/AddGame/AddGameView.swift 7b5fad9f:PLAYER-GUIDE.md -->
Vérifie la mise à jour et les DLC dans la liste des fichiers. Vérifie le nom, la destination et tout avertissement d’espace disque avant de compiler. **Ajouter uniquement à la bibliothèque** garde le jeu pour plus tard.

<!-- missing add-review: L’étape « Vérification » avec un jeu inventé. -->

## Compile
<!-- step build code 7b5fad9f:apps/mac/OortMac/Views/AddGame/AddGameStepThreeView.swift 7b5fad9f:PLAYER-GUIDE.md -->
Choisis **Ajouter et compiler** pour lancer la compilation ou mettre le jeu en file d’attente. Tu peux revenir à la bibliothèque pendant la compilation, dont la durée dépend du jeu et du Mac. Aucun vrai jeu n’a été compilé pour vérifier ce guide.

![Un jeu inventé, bouton Compiler](../../media/mac/game-build.fr.webp)
