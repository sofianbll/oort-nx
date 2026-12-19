---
title: Installer
system: windows
topic: install
order: 1
minutes: 5
tried: Essayé sur une machine neuve de GitHub, avec des jeux inventés, un faux Steam et de faux services. Un joueur a lancé un jeu sur son PC avec l’alpha.1, pas encore avec celle-ci.
captures: missing:release-page, missing:checksum, missing:smartscreen, missing:installer, setup-welcome
---

## Télécharge
<!-- step download code 7b5fad9f:apps/pc/src-tauri/tauri.conf.json https://github.com/sofianbll/oort-nx/releases/latest -->
Télécharge l’installateur de la dernière version sur la [page des versions](https://github.com/sofianbll/oort-nx/releases/latest). Choisis `Oort-NX-Windows-<version>-x64-setup.exe` pour un PC x64 ou `Oort-NX-Windows-<version>-arm64-setup.exe` pour un PC ARM64. Nous n’avons pas vérifié Windows 10.

<!-- missing release-page: La page de la version sur GitHub, fichiers dépliés. -->

## Compare l’empreinte
<!-- step checksum code 7b5fad9f:apps/pc/tests/windows/prove.ps1 https://github.com/sofianbll/oort-nx/releases/latest -->
Dans la liste des fichiers de la version, relève l’empreinte `sha256:` de ton installateur. Dans PowerShell, lance `Get-FileHash` sur ce fichier. Si le résultat ne correspond pas à l’empreinte, supprime l’installateur.

<!-- missing checksum: Le terminal avec l’empreinte et sa réponse. -->

## Passe l’avertissement
<!-- step warning code 7b5fad9f:apps/pc/tests/windows/prove.ps1 https://github.com/sofianbll/oort-nx/releases/tag/windows-v0.1.0-alpha.2 -->
Si Windows affiche « Windows a protégé votre ordinateur », ne poursuis qu’après avoir vérifié l’empreinte de l’installateur. Choisis alors **Informations complémentaires**, puis **Exécuter quand même**.

<!-- missing smartscreen: La fenêtre SmartScreen, avant et après « Informations complémentaires ». -->

## Suis l’installation
<!-- step run checked 7b5fad9f:apps/pc/tests/windows/prove.ps1 -->
Lance l’installateur pour ton compte, sans droits d’administrateur. Si WebView2 manque, l’installateur tente de le télécharger auprès de Microsoft. Ce cas n’a pas été essayé.

<!-- missing installer: Les fenêtres de l’installateur, une par une. -->

## Ouvre Oort NX
<!-- step open checked 7b5fad9f:apps/pc/tests/windows/prove.ps1 -->
Ouvre Oort NX depuis le menu **Démarrer**. Au premier lancement, **Bienvenue dans Oort NX** s’affiche. Choisis **Passer les premiers pas** pour fermer l’accueil.

![L’accueil guidé, page 1](../../media/windows/setup-welcome.fr.webp)
