---
title: Images et informations d’un jeu
system: linux
topic: settings-pictures
order: 9
version: 0.1.0-alpha.2
minutes: 3
tried: Essayé sur une machine neuve de GitHub (Ubuntu 24.04), avec des jeux inventés et un faux Steam. Jamais sur l’ordinateur d’un joueur.
captures: pictures, pictures, online-asked, online-found, online-results, integrations-on
---

## Ouvre la page
<!-- step open code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Companion+Own.swift -->
Sur un jeu : **Options › Images et informations**.

![Images et informations d’un programme inventé (capturé sous Windows)](../../media/windows/pictures.fr.webp)

## Choisis tes images
<!-- step own code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Companion+Own.swift 7b5fad9f:apps/pc/tests/companion/OwnTests.swift -->
Jaquette, icône, arrière-plan ou logo : un fichier PNG, JPEG ou WebP. Il est copié dans le dossier d’Oort ; l’original ne change pas.

![Images et informations d’un programme inventé (capturé sous Windows)](../../media/windows/pictures.fr.webp)

## Cherche en ligne, si tu dis oui
<!-- step ask code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Online.swift -->
Oort envoie le nom du jeu ou son numéro Steam, et ta langue, au magasin Steam, à Wikidata et à Wikipédia. Vérifié sous Windows avec de faux services, jamais avec les vrais.

![La question avant de chercher en ligne (capturé sous Windows)](../../media/windows/online-asked.fr.webp)

## Regarde ce qui est trouvé
<!-- step found code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Online.swift -->
Jaquette, description, année et genres arrivent seuls. Wikipédia limite les demandes : c’est surtout le magasin Steam qui répond.

![Le programme inventé, avec ce qui a été trouvé (capturé sous Windows)](../../media/windows/online-found.fr.webp)

## Corrige
<!-- step right code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Online.swift -->
Mauvais jeu ? **Informations en ligne**, puis le bon. **Aucun de ces jeux** efface ce qui vient d’internet pour ce jeu.

![Le choix du bon jeu (capturé sous Windows)](../../media/windows/online-results.fr.webp)

## Coupe ou efface
<!-- step off code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Online.swift -->
**Réglages › Intégrations › Toutes les intégrations › Informations en ligne** : choisis **Supprimer ce qui a été trouvé en ligne**, puis coupe l’option. Tes images restent.

![Réglages › Intégrations, informations en ligne actives (capturé sous Windows)](../../media/windows/integrations-on.fr.webp)
