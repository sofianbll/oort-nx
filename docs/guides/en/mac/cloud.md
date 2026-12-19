---
title: Cloud library (Google Drive)
system: mac
topic: cloud
order: 10
minutes: 10
tried: Checked only with a fake Google Drive.
captures: settings-cloud, settings-cloud, cloud-account, cloud-folder, cloud-tab, settings-cloud
---

## What it is for
<!-- step what code 7b5fad9f:PLAYER-GUIDE.md 7b5fad9f:core/OortLibrary/Library/RcloneConfiguration.swift -->
Keep your built games online and find them on another Mac. The cloud library only works with Google Drive and does not sync your saves. Keep a copy of what matters.

![Settings › Cloud library](../../media/mac/settings-cloud.en.webp)

## The tool: rclone
<!-- step tool code 7b5fad9f:core/OortLibrary/Library/RcloneDownload.swift 7b5fad9f:apps/mac/OortMac/Views/Settings/SettingsCloudLibrarySection.swift -->
Oort uses the copy of rclone already on your Mac or asks before downloading it from rclone.org. To use your own copy, select **Show** under **Advanced**, then **Choose…** in the **rclone** row.

![Settings › Cloud library](../../media/mac/settings-cloud.en.webp)

## Connect your Google account
<!-- step account checked 7b5fad9f:apps/mac/OortMac/Views/Settings/CloudSetupAssistant.swift 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_cloud_screens.py -->
In **Settings › Cloud library**, choose **Sign in** or **Change** if an account is already set up. The assistant may offer **Keep this account**, **I have an ID** or **Help me create it**. Google gives rclone access to your whole Drive, not to one folder.

![The cloud assistant, step 1](../../media/mac/cloud-account.en.webp)

## Choose the folders
<!-- step folder checked 7b5fad9f:apps/mac/OortMac/Views/Settings/CloudSetupAssistant.swift 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_cloud_screens.py -->
Check your **ROM library** and your **Game library**, then choose **Continue**. Oort asks before creating the missing folders, with **Create these two folders?** if both are missing. At **It’s ready**, **See my games** turns on the library and filters your collection to **Cloud**.

![The cloud assistant, step 2](../../media/mac/cloud-folder.en.webp)

## Download a game
<!-- step use checked 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_store_next_step.py 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_cloud_screens.py -->
The **Cloud** tab shows games missing their app or files on this Mac. **Download app** installs the game app. If only the files are online, choose **Download game files**, then **Build**.

![The Cloud tab with an invented game (picture in French)](../../media/mac/cloud-tab.fr.webp)

## Disconnect Google Drive
<!-- step stop code 7b5fad9f:apps/mac/OortMac/Views/Settings/SettingsCloudLibrarySection.swift 7b5fad9f:PLAYER-GUIDE.md -->
In **Settings › Cloud library**, choose **Disconnect**. If you saved Google client credentials, choose **Disconnect and keep the ID and secret** or **Erase everything**. Your files stay in Drive; disconnecting may affect other tools that use that rclone connection.

![Settings › Cloud library](../../media/mac/settings-cloud.en.webp)
