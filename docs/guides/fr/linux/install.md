---
title: Installer
system: linux
topic: install
order: 1
minutes: 5
tried: Essayé sur une machine neuve de GitHub (Ubuntu 24.04), avec des jeux inventés et un faux Steam. Jamais sur l’ordinateur d’un joueur.
captures: missing:release-page, missing:checksum, missing:apt-install, setup-welcome
---

## Télécharge
<!-- step download code 7b5fad9f:apps/pc/src-tauri/tauri.conf.json https://github.com/sofianbll/oort-nx/releases/latest -->
Télécharge `Oort-NX-Linux-<version>-x64.deb` sur la [page des versions](https://github.com/sofianbll/oort-nx/releases/latest). Il faut un Linux x86-64 qui accepte les paquets `.deb`. Les essais du projet utilisent Ubuntu 24.04.

<!-- missing release-page: La page de la version sur GitHub, fichiers dépliés. -->

## Compare l’empreinte
<!-- step checksum code 7b5fad9f:apps/pc/tests/linux/prove.sh https://github.com/sofianbll/oort-nx/releases/latest -->
Dans la liste des fichiers de la version, relève l’empreinte `sha256:` du `.deb`. Dans le dossier du téléchargement, lance `sha256sum Oort-NX-Linux-<version>-x64.deb` avec le numéro de version à la place de `<version>`. Si les 64 caractères avant le nom du fichier ne correspondent pas à l’empreinte après `sha256:`, supprime le paquet.

<!-- missing checksum: Le terminal avec l’empreinte et sa réponse. -->

## Installe le paquet
<!-- step run checked 7b5fad9f:apps/pc/tests/linux/prove.sh -->
Dans le dossier du téléchargement, lance `sudo apt install ./Oort-NX-Linux-<version>-x64.deb` avec le numéro de version à la place de `<version>`. APT installe aussi les dépendances nécessaires.

<!-- missing apt-install: Le terminal pendant l’installation du .deb. -->

## Ouvre Oort NX
<!-- step open checked 7b5fad9f:apps/pc/tests/linux/prove.sh -->
Ouvre Oort NX depuis le menu des applications. Au premier lancement, **Bienvenue dans Oort NX** s’affiche. Choisis **Passer les premiers pas** pour fermer l’accueil.

![L’accueil guidé, page 1](../../media/linux/setup-welcome.fr.webp)
