---
title: Dépannage
system: ios
topic: troubleshooting
order: 12
version: 0.1.0-alpha.1
minutes: 3
tried: Essayé seulement sur simulateur (iPhone et iPad, iOS 27.2) avec des jeux inventés. Jamais sur un vrai appareil.
captures: settings-end, code-refused, damaged, settings-end
---

## L’app ne s’ouvre plus
<!-- step expired code beb81a9b:mobile/Sources/OortMobile/SettingsScreens.swift beb81a9b:mobile/Sources/ShellHost/ProvisioningProfile.swift -->
Sa signature a sans doute expiré ; avant cela, un bandeau en haut de **Réglages** te prévient. Rafraîchis Oort NX dans SideStore, ou l’outil qui l’a signé, avec le même compte : **Comment rafraîchir** montre comment. Tes jeux et sauvegardes doivent rester ; pas essayé.

![Le bas des Réglages](../../media/ios/settings-end.fr.webp)

## Le code du jeu est refusé
<!-- step code checked beb81a9b:mobile/UITests/OortUITests.swift -->
Oort dit **Le code de ce jeu n’a pas pu être chargé. Ajoute à nouveau le jeu depuis son dossier .framework.** Il n’est pas signé comme l’app, ou il est abîmé.

![Le message d’un code refusé](../../media/ios/code-refused.fr.webp)

## Un jeu porte un point d’exclamation
<!-- step damaged checked beb81a9b:mobile/UITests/OortUITests.swift -->
Touche **Voir le problème** sur le jeu. Sa fiche dit ce qui manque, sous **En cas de problème**. Touche ensuite **Ajouter à nouveau** et choisis le dossier .framework.

![Un jeu inventé abîmé](../../media/ios/damaged.fr.webp)

## Raconte le problème
<!-- step report code beb81a9b:SECURITY.md beb81a9b:CONTRIBUTING.md -->
[Ouvre un signalement](https://github.com/sofianbll/oort-nx/issues/new/choose) avec ton appareil, ta version d’iOS et celle d’Oort. Ni jeu, ni clé, ni sauvegarde.

![Le bas des Réglages](../../media/ios/settings-end.fr.webp)
