---
title: Ajouter tes jeux Steam
system: mac
topic: add-steam
order: 5
minutes: 3
tried: Vérifié par des contrôles automatiques avec des jeux inventés. Ni vrai jeu lancé, ni vrai transfert Drive, ni vraie manette avec cette version.
captures: settings-integrations, settings-integrations, steam-spotlight
---

## Active Steam
<!-- step on checked 7b5fad9f:apps/mac/OortMac/Views/Settings/SettingsSourcesSection.swift 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_settings_confirmations.py -->
Dans **Réglages › Intégrations**, active **Steam**, puis choisis **Enregistrer**. Oort lit la liste des jeux installés sans modifier les fichiers de Steam.

![Réglages › Intégrations](../../media/mac/settings-integrations.fr.webp)

## Actualise
<!-- step refresh code 7b5fad9f:apps/mac/OortMac/Views/Settings/SettingsSourcesSection.swift 7b5fad9f:docs/how-it-works/steam.md -->
Sur la ligne **Actualiser Steam**, choisis **Actualiser** pour relire la liste. Oort recherche des jeux Mac natifs dans tes bibliothèques Steam.

![Réglages › Intégrations](../../media/mac/settings-integrations.fr.webp)

## Joue
<!-- step play checked 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_profiles.py 7b5fad9f:docs/how-it-works/steam.md -->
Choisis **Jouer** pour demander à Steam de lancer le jeu. La vérification automatique a simulé cette demande.

![Un jeu Steam inventé (image en anglais)](../../media/mac/steam-spotlight.en.webp)
