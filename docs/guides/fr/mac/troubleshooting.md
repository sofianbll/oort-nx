---
title: Dépannage
system: mac
topic: troubleshooting
order: 14
minutes: 5
tried: Vérifié par des contrôles automatiques avec des jeux inventés. Ni vrai jeu lancé, ni vrai transfert Drive, ni vraie manette avec cette version.
captures: settings-integrations, settings-engine, game-build, settings-cloud, settings-about
---

## Il manque un jeu Steam
<!-- step steam code 7b5fad9f:PLAYER-GUIDE.md 7b5fad9f:apps/mac/OortMac/Views/Settings/SettingsSourcesSection.swift -->
Dans **Réglages › Intégrations**, vérifie le dossier Steam, puis choisis **Actualiser** sur la ligne **Actualiser Steam**. Vérifie que c’est bien la version native pour Mac qui est installée.

![Réglages › Intégrations](../../media/mac/settings-integrations.fr.webp)

## Compiler est bloqué
<!-- step build code 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_build_gates.py e00e161e:engines/nxnative/NxnativeAdapter/Setup/SetupCheck.swift e00e161e:apps/mac/OortMac/ViewModels/SetupCheckModel.swift 7b5fad9f:PLAYER-GUIDE.md https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components -->
Dans **Réglages › Switch › Moteur**, vérifie l’état du moteur et des outils. Un jeu déjà compilé se lance quand même.

![Réglages › Switch › Moteur](../../media/mac/settings-engine.fr.webp)

Si Xcode installe encore **Metal Toolchain** ou si Oort indique **Téléchargement…**, attends la fin avant de vérifier la carte **Compilateur Metal**.

Pour vérifier l’installation, [suis les étapes de préparation de Xcode et de Metal](add-switch.md#tools).

Si aucune installation n’est en cours et qu’Oort propose le bouton :

- pour **Non installé**, choisis **Installer**
- pour **Non certifié**, choisis **Installer** suivi de la version attendue

Si le blocage persiste, ne lance pas de nouvelle compilation. Note les versions de Xcode et de Metal affichées par Oort avant de signaler le problème.

## Fichiers du jeu introuvables
<!-- step files code 7b5fad9f:PLAYER-GUIDE.md 7b5fad9f:apps/mac/OortMac/Views/GameOptions/GameOptionsView+Rows.swift -->
Pour recompiler, ouvre **Options du jeu › Tous les réglages › App Mac**, puis choisis **Associer les sources…**. Pour jouer, l’app suffit.

![Un jeu inventé, bouton Compiler](../../media/mac/game-build.fr.webp)

## Le cloud ne répond pas
<!-- step cloud checked 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_cloud_shelf.py 7b5fad9f:apps/mac/OortMac/Views/Settings/SettingsCloudLibrarySection.swift -->
Dans **Réglages › Bibliothèque cloud**, ouvre **Avancé** avec **Afficher**. Si un compte est connecté, choisis **Tester** sur la ligne **Tester la connexion**. Le statut du compte indique le résultat.

![Réglages › Bibliothèque cloud](../../media/mac/settings-cloud.fr.webp)

## Raconte le problème
<!-- step report code 7b5fad9f:SECURITY.md 7b5fad9f:CONTRIBUTING.md -->
[Ouvre un signalement](https://github.com/sofianbll/oort-nx/issues) et indique ce que tu faisais, ce que tu as vu et tes versions. Relis le texte de **Copier le diagnostic** avant de le coller. N’y joins ni jeu, ni clé, ni sauvegarde.

![Réglages › Informations dans une copie de développement 0.6.2, avec la commande Copier le diagnostic](../../media/mac/settings-about.fr.webp)
