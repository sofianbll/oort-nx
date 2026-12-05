---
title: Installer
system: linux
topic: install
order: 1
version: 0.1.0-alpha.2
minutes: 5
tried: Essayé sur une machine neuve de GitHub (Ubuntu 24.04), avec des jeux inventés et un faux Steam. Jamais sur l’ordinateur d’un joueur.
captures: missing:release-page, missing:checksum, missing:apt-install, setup-welcome
---

## Télécharge
<!-- step download code 7b5fad9f:apps/pc/src-tauri/tauri.conf.json https://github.com/sofianbll/oort-nx/releases/latest -->
Prends `Oort-NX-Linux-<version>-x64.deb` sur la [page des versions](https://github.com/sofianbll/oort-nx/releases/latest). Il faut un Linux 64 bits qui lit les paquets .deb ; seul Ubuntu 24.04 a été essayé.

<!-- missing release-page: La page de la version sur GitHub, fichiers dépliés. -->

## Compare l’empreinte
<!-- step checksum code 7b5fad9f:apps/pc/tests/linux/prove.sh https://github.com/sofianbll/oort-nx/releases/latest -->
Si la page de la version propose un fichier d’empreintes (`SHA256SUMS`), lance `sha256sum -c SHA256SUMS --ignore-missing` dans le dossier du téléchargement : il doit répondre OK. Sinon, supprime le fichier.

<!-- missing checksum: Le terminal avec l’empreinte et sa réponse. -->

## Installe le paquet
<!-- step run checked 7b5fad9f:apps/pc/tests/linux/prove.sh -->
Dans le dossier du téléchargement : `sudo apt install ./Oort-NX-Linux-<version>-x64.deb`. Les bibliothèques nécessaires viennent avec.

<!-- missing apt-install: Le terminal pendant l’installation du .deb. -->

## Ouvre Oort NX
<!-- step open checked 7b5fad9f:apps/pc/tests/linux/prove.sh -->
Il est dans le menu des applications. **Bienvenue dans Oort NX** s’ouvre ; choisis **Passer les premiers pas** pour la quitter.

![L’accueil guidé, page 1](../../media/linux/setup-welcome.fr.webp)
