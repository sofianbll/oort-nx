---
title: Cloud library (Google Drive)
system: mac
topic: cloud
order: 10
version: 0.5.0-beta.3
minutes: 10
tried: Never tried with a real Google Drive in this version: only against a fake Drive.
captures: settings-cloud, settings-cloud, cloud-account, cloud-folder, cloud-tab, settings-cloud
---

## What it is for
<!-- step what code 7b5fad9f:PLAYER-GUIDE.md 7b5fad9f:core/OortLibrary/Library/RcloneConfiguration.swift -->
Keeping your built games online and finding them on another Mac. Only Google Drive is supported, and your saves are not in it. **Keep a copy of what matters.**

![Settings › Cloud library](../../media/mac/settings-cloud.en.webp)

## The tool: rclone
<!-- step tool code 7b5fad9f:core/OortLibrary/Library/RcloneDownload.swift 7b5fad9f:apps/mac/OortMac/Views/Settings/SettingsCloudLibrarySection.swift -->
Oort uses the rclone already on your Mac, or asks before taking rclone.org’s. **Advanced** lets you choose yours.

![Settings › Cloud library](../../media/mac/settings-cloud.en.webp)

## Connect Google
<!-- step account checked 7b5fad9f:apps/mac/OortMac/Views/Settings/CloudSetupAssistant.swift 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_cloud_screens.py -->
In **Settings › Cloud library**, choose **Sign in**; the assistant offers **Keep this account** when it sees one. Without a Google client ID, choose **I have an ID** or **Help me create it**. Google gives rclone access to your whole Drive, not to one folder.

![The cloud assistant, step 1](../../media/mac/cloud-account.en.webp)

## Choose the folders
<!-- step folder checked 7b5fad9f:apps/mac/OortMac/Views/Settings/CloudSetupAssistant.swift 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_cloud_screens.py -->
Check your **ROM library** and your **Game library**, then choose **Continue**. Oort asks before it creates a folder (**Create these two folders?**). At **It’s ready**, **See my games** turns on the library and opens the Cloud tab.

![The cloud assistant, step 2](../../media/mac/cloud-folder.en.webp)

## Download a game
<!-- step use checked 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_store_next_step.py 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_cloud_screens.py -->
The **Cloud** tab shows what is online. **Download app** brings it back; **Download game files** then asks you to build.

![The Cloud tab with an invented game (picture in French)](../../media/mac/cloud-tab.fr.webp)

## Unplug
<!-- step stop code 7b5fad9f:apps/mac/OortMac/Views/Settings/SettingsCloudLibrarySection.swift 7b5fad9f:PLAYER-GUIDE.md -->
**Disconnect**, in **Settings › Cloud library**. If Oort keeps your Google ID and secret, it asks: **Disconnect and keep the ID and secret** or **Erase everything**. Files stay in your Drive, and other tools may use that rclone connection.

![Settings › Cloud library](../../media/mac/settings-cloud.en.webp)
