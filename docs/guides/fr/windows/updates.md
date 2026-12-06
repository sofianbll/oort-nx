---
title: Mettre à jour
system: windows
topic: updates
order: 11
version: 0.1.0-alpha.2
minutes: 2
tried: Essayé sur une machine neuve de GitHub, avec des jeux inventés, un faux Steam et de faux services. Un joueur a lancé un jeu sur son PC avec l’alpha.1, pas encore avec celle-ci.
captures: settings-about, whats-new
---

## Regarde ta version
<!-- step check code 7b5fad9f:apps/pc/ui/app.js https://github.com/sofianbll/oort-nx/releases/tag/windows-v0.1.0-alpha.2 -->
Elle est dans **Réglages › Informations**, sur la ligne **Version**, qui ouvre la page des versions dans ton navigateur. Oort ne cherche pas les mises à jour tout seul sur ce système.

![Réglages › Informations](../../media/windows/settings-about.fr.webp)

## Installe par-dessus
<!-- step over checked 7b5fad9f:apps/pc/tests/windows/prove.ps1 7b5fad9f:apps/pc/tests/update.js -->
Lance le nouvel installateur sans désinstaller. La bibliothèque, le temps de jeu et les réglages restent ; rien de nouveau ne s’active seul.

![Les nouveautés, au premier démarrage après la mise à jour](../../media/windows/whats-new.fr.webp)
