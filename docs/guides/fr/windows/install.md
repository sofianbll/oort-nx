---
title: Installer
system: windows
topic: install
order: 1
version: 0.1.0-alpha.2
minutes: 5
tried: Essayé sur une machine neuve de GitHub, avec des jeux inventés, un faux Steam et de faux services. Un joueur a lancé un jeu sur son PC avec l’alpha.1, pas encore avec celle-ci.
captures: missing:release-page, missing:checksum, missing:smartscreen, missing:installer, setup-welcome
---

## Télécharge
<!-- step download code 7b5fad9f:apps/pc/src-tauri/tauri.conf.json https://github.com/sofianbll/oort-nx/releases/latest -->
Prends l’installateur Windows de la dernière version sur la [page des versions](https://github.com/sofianbll/oort-nx/releases/latest) : `Oort-NX-Windows-<version>-x64-setup.exe`, ou `-arm64-` sur un PC ARM. Il faut Windows 10 ou 11 en 64 bits ; Windows 10 n’a pas été essayé.

<!-- missing release-page: La page de la version sur GitHub, fichiers dépliés. -->

## Compare l’empreinte
<!-- step checksum code 7b5fad9f:apps/pc/tests/windows/prove.ps1 https://github.com/sofianbll/oort-nx/releases/latest -->
Si la page de la version propose un fichier d’empreintes, `SHA256SUMS`, lance `Get-FileHash` sur l’installateur dans PowerShell : le résultat doit correspondre à sa ligne dans ce fichier. S’il diffère, supprime le fichier.

<!-- missing checksum: Le terminal avec l’empreinte et sa réponse. -->

## Passe l’avertissement
<!-- step warning code 7b5fad9f:apps/pc/tests/windows/prove.ps1 https://github.com/sofianbll/oort-nx/releases/tag/windows-v0.1.0-alpha.2 -->
L’installateur n’est pas signé : Windows affiche « Windows a protégé votre ordinateur ». Choisis **Informations complémentaires**, puis **Exécuter quand même**, seulement pour ce fichier vérifié.

<!-- missing smartscreen: La fenêtre SmartScreen, avant et après « Informations complémentaires ». -->

## Suis l’installation
<!-- step run checked 7b5fad9f:apps/pc/tests/windows/prove.ps1 -->
Elle se fait pour ton compte, sans droits d’administrateur. Si WebView2 manque, l’installateur prend celui de Microsoft ; ce cas n’a pas été essayé.

<!-- missing installer: Les fenêtres de l’installateur, une par une. -->

## Ouvre Oort NX
<!-- step open checked 7b5fad9f:apps/pc/tests/windows/prove.ps1 -->
Il est dans le menu Démarrer. **Bienvenue dans Oort NX** s’ouvre ; choisis **Passer les premiers pas** pour la quitter.

![L’accueil guidé, page 1](../../media/windows/setup-welcome.fr.webp)
