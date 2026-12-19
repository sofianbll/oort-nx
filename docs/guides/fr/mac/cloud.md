---
title: Bibliothèque cloud (Google Drive)
system: mac
topic: cloud
order: 10
minutes: 10
tried: Vérifié uniquement avec un faux Google Drive.
captures: settings-cloud, settings-cloud, cloud-account, cloud-folder, cloud-tab, settings-cloud
---

## À quoi ça sert
<!-- step what code 7b5fad9f:PLAYER-GUIDE.md 7b5fad9f:core/OortLibrary/Library/RcloneConfiguration.swift -->
Garde en ligne tes jeux compilés et retrouve-les sur un autre Mac. La bibliothèque cloud fonctionne uniquement avec Google Drive et ne synchronise pas tes sauvegardes. Garde une copie de ce qui compte.

![Réglages › Bibliothèque cloud](../../media/mac/settings-cloud.fr.webp)

## L’outil : rclone
<!-- step tool code 7b5fad9f:core/OortLibrary/Library/RcloneDownload.swift 7b5fad9f:apps/mac/OortMac/Views/Settings/SettingsCloudLibrarySection.swift -->
Oort utilise le rclone déjà sur ton Mac ou te demande avant de le télécharger depuis rclone.org. Pour utiliser ta propre copie, ouvre **Avancé** avec **Afficher**, puis choisis **Choisir…** sur la ligne **rclone**.

![Réglages › Bibliothèque cloud](../../media/mac/settings-cloud.fr.webp)

## Connecte Google
<!-- step account checked 7b5fad9f:apps/mac/OortMac/Views/Settings/CloudSetupAssistant.swift 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_cloud_screens.py -->
Dans **Réglages › Bibliothèque cloud**, choisis **Se connecter** ou **Changer** si un compte est déjà configuré. Selon le cas, l’assistant propose **Garder ce compte**, **J’ai un identifiant** ou **Aide-moi à le créer**. Google accorde à rclone l’accès à tout ton Drive, pas à un seul dossier.

![L’assistant cloud, étape 1](../../media/mac/cloud-account.fr.webp)

## Choisis les dossiers
<!-- step folder checked 7b5fad9f:apps/mac/OortMac/Views/Settings/CloudSetupAssistant.swift 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_cloud_screens.py -->
Vérifie ta **Bibliothèque de ROM** et ta **Bibliothèque de jeux**, puis choisis **Continuer**. Oort demande avant de créer les dossiers manquants, avec **Créer ces deux dossiers ?** s’il en manque deux. À **C’est prêt**, **Voir mes jeux** active la bibliothèque et filtre la collection sur **Cloud**.

![L’assistant cloud, étape 2](../../media/mac/cloud-folder.fr.webp)

## Télécharge un jeu
<!-- step use checked 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_store_next_step.py 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_cloud_screens.py -->
L’onglet **Cloud** montre les jeux auxquels il manque l’app ou des fichiers sur ce Mac. **Télécharger l’app** installe l’app du jeu. Si seuls les fichiers sont en ligne, choisis **Télécharger les fichiers du jeu**, puis **Compiler**.

![L’onglet Cloud avec un jeu inventé](../../media/mac/cloud-tab.fr.webp)

## Débranche
<!-- step stop code 7b5fad9f:apps/mac/OortMac/Views/Settings/SettingsCloudLibrarySection.swift 7b5fad9f:PLAYER-GUIDE.md -->
Dans **Réglages › Bibliothèque cloud**, choisis **Déconnecter**. Si tu as enregistré des identifiants client Google, choisis **Déconnecter et garder l’ID et le secret** ou **Tout effacer**. Les fichiers restent dans ton Drive ; la déconnexion peut affecter d’autres outils qui utilisent cette connexion rclone.

![Réglages › Bibliothèque cloud](../../media/mac/settings-cloud.fr.webp)
