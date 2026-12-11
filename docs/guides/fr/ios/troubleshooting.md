---
title: Dépannage
system: ios
topic: troubleshooting
order: 12
minutes: 3
tried: Essayé seulement sur simulateur (iPhone et iPad, iOS 27.2) avec des jeux inventés. Jamais sur un vrai appareil.
captures: settings-end, code-refused, damaged, settings-end
---

## L’app ne s’ouvre plus
<!-- step expired code beb81a9b:mobile/Sources/OortMobile/SettingsScreens.swift beb81a9b:mobile/Sources/ShellHost/ProvisioningProfile.swift -->
La signature a peut-être expiré. Si Oort connaît la date d’expiration, un avertissement apparaît dans **Réglages** quand il reste 48 heures ou moins. Rafraîchis Oort NX avec le même outil et le même compte, sans supprimer l’app, car iOS effacerait tes sauvegardes : nous ne l’avons pas essayé.

![Le bas des Réglages](../../media/ios/settings-end.fr.webp)

## Le code du jeu est refusé
<!-- step code checked beb81a9b:mobile/UITests/OortUITests.swift -->
Si Oort indique « Le code de ce jeu n’a pas pu être chargé », ajoute à nouveau son dossier `.framework`, signé avec le même certificat qu’Oort. Le message parle de ton Mac, mais Oort sur Mac ne sait pas encore préparer de jeu pour iPhone ou iPad.

![Le message d’un code refusé](../../media/ios/code-refused.fr.webp)

## Un jeu porte un point d’exclamation
<!-- step damaged checked beb81a9b:mobile/UITests/OortUITests.swift -->
Dans **Bibliothèque**, touche le jeu pour ouvrir sa fiche. Dans **À la une**, touche **Voir le problème** quand ce bouton apparaît. La fiche indique la cause et peut afficher des détails sous **En cas de problème**.

![Un jeu inventé abîmé](../../media/ios/damaged.fr.webp)

## Raconte le problème
<!-- step report code beb81a9b:SECURITY.md beb81a9b:CONTRIBUTING.md -->
[Ouvre un signalement](https://github.com/sofianbll/oort-nx/issues/new/choose) avec ton appareil, ta version d’iOS et celle d’Oort. Ne joins ni jeu, ni clé, ni sauvegarde.

![Le bas des Réglages](../../media/ios/settings-end.fr.webp)
