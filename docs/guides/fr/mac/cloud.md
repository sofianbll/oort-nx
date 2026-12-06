---
title: Bibliothèque cloud (Google Drive)
system: mac
topic: cloud
order: 10
version: 0.5.0-beta.3
minutes: 10
tried: Jamais essayée avec un vrai Google Drive dans cette version : seulement contre un faux Drive.
captures: settings-cloud, settings-cloud, cloud-account, cloud-folder, cloud-tab, settings-cloud
---

## À quoi ça sert
<!-- step what code 7b5fad9f:PLAYER-GUIDE.md 7b5fad9f:core/OortLibrary/Library/RcloneConfiguration.swift -->
Garder en ligne tes jeux compilés et les retrouver sur un autre Mac. Seul Google Drive est pris en charge, et tes sauvegardes n’y sont pas. **Garde une copie de ce qui compte.**

![Réglages › Bibliothèque cloud](../../media/mac/settings-cloud.fr.webp)

## L’outil : rclone
<!-- step tool code 7b5fad9f:core/OortLibrary/Library/RcloneDownload.swift 7b5fad9f:apps/mac/OortMac/Views/Settings/SettingsCloudLibrarySection.swift -->
Oort utilise le rclone déjà sur ton Mac, ou demande avant de prendre celui de rclone.org. **Avancé** permet de choisir le tien.

![Réglages › Bibliothèque cloud](../../media/mac/settings-cloud.fr.webp)

## Connecte Google
<!-- step account checked 7b5fad9f:apps/mac/OortMac/Views/Settings/CloudSetupAssistant.swift 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_cloud_screens.py -->
Dans **Réglages › Bibliothèque cloud**, choisis **Se connecter** ; l’assistant propose **Garder ce compte** s’il en voit un. Sans identifiant client Google, choisis **J’ai un identifiant** ou **Aide-moi à le créer**. Google accorde à rclone l’accès à tout ton Drive, pas à un seul dossier.

![L’assistant cloud, étape 1](../../media/mac/cloud-account.fr.webp)

## Choisis les dossiers
<!-- step folder checked 7b5fad9f:apps/mac/OortMac/Views/Settings/CloudSetupAssistant.swift 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_cloud_screens.py -->
Vérifie ta **Bibliothèque de ROM** et ta **Bibliothèque de jeux**, puis choisis **Continuer**. Oort demande avant de créer un dossier (**Créer ces deux dossiers ?**). À **C’est prêt**, **Voir mes jeux** active la bibliothèque et ouvre l’onglet Cloud.

![L’assistant cloud, étape 2](../../media/mac/cloud-folder.fr.webp)

## Télécharge un jeu
<!-- step use checked 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_store_next_step.py 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_cloud_screens.py -->
L’onglet **Cloud** montre ce qui est en ligne. **Télécharger l’app** la ramène ; **Télécharger les fichiers du jeu** demande ensuite de compiler.

![L’onglet Cloud avec un jeu inventé](../../media/mac/cloud-tab.fr.webp)

## Débranche
<!-- step stop code 7b5fad9f:apps/mac/OortMac/Views/Settings/SettingsCloudLibrarySection.swift 7b5fad9f:PLAYER-GUIDE.md -->
**Déconnecter**, dans **Réglages › Bibliothèque cloud**. Si Oort garde ton ID et ton secret Google, il demande : **Déconnecter et garder l’ID et le secret** ou **Tout effacer**. Les fichiers restent dans ton Drive, et d’autres outils peuvent utiliser cette connexion rclone.

![Réglages › Bibliothèque cloud](../../media/mac/settings-cloud.fr.webp)
