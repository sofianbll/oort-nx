---
title: Images et informations d’un jeu
system: linux
topic: settings-pictures
order: 9
minutes: 3
tried: Essayé sur une machine neuve de GitHub (Ubuntu 24.04), avec des jeux inventés et un faux Steam. Jamais sur l’ordinateur d’un joueur.
captures: pictures, pictures, online-asked, online-found, online-results, integrations-on
---

## Ouvre la page
<!-- step open code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Companion+Own.swift -->
Dans les **Options** du jeu, choisis **Tous les réglages**, puis **Fiche et images**.

![Images et informations d’un programme inventé (capturé sous Windows)](../../media/windows/pictures.fr.webp)

## Choisis tes images
<!-- step own code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Companion+Own.swift 7b5fad9f:apps/pc/tests/companion/OwnTests.swift -->
Choisis **Jaquette**, **Icône**, **Arrière-plan** ou **Logo**, puis un fichier PNG, JPEG ou WebP. Oort copie l’image dans son dossier sans modifier l’original.

![Images et informations d’un programme inventé (capturé sous Windows)](../../media/windows/pictures.fr.webp)

## Cherche en ligne, si tu dis oui
<!-- step ask code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Online.swift -->
Si tu acceptes, Oort interroge le magasin Steam, Wikidata ou Wikipédia. Selon le service, la demande peut inclure le nom du jeu, son numéro Steam ou ta langue. L’essai Windows utilise de faux services.

![La question avant de chercher en ligne (capturé sous Windows)](../../media/windows/online-asked.fr.webp)

## Regarde ce qui est trouvé
<!-- step found code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Online.swift -->
Oort affiche la jaquette, la description, l’année et les genres qu’il trouve. Si Wikipédia refuse les requêtes, Oort garde les résultats déjà obtenus.

![Le programme inventé, avec ce qui a été trouvé (capturé sous Windows)](../../media/windows/online-found.fr.webp)

## Corrige
<!-- step right code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Online.swift -->
Ouvre **Informations en ligne** et choisis le bon jeu. **Aucun de ces jeux** efface les résultats en ligne pour ce jeu et arrête sa recherche automatique.

![Le choix du bon jeu (capturé sous Windows)](../../media/windows/online-results.fr.webp)

## Coupe ou efface
<!-- step off code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Online.swift -->
Dans **Réglages › Intégrations › Toutes les intégrations › Informations en ligne**, désactive la recherche. Choisis **Supprimer ce qui a été trouvé en ligne** si le bouton apparaît, puis confirme avec **Supprimer**. Tes images restent.

![Réglages › Intégrations, informations en ligne actives (capturé sous Windows)](../../media/windows/integrations-on.fr.webp)
