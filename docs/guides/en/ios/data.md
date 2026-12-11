---
title: What Oort reads, writes and sends
system: ios
topic: data
order: 13
minutes: 2
tried: Tried only in a simulator (iPhone and iPad, iOS 27.2) with invented games. Never on a real device.
captures: picker, settings, settings
---

## Reads
<!-- step reads code beb81a9b:mobile/Sources/OortMobile/FrameworkImport.swift beb81a9b:mobile/PROVENANCE.md -->
Oort reads the games you add and the folders you choose in Files.

![Apple’s Files](../../media/ios/picker.en.webp)

## Writes
<!-- step writes code beb81a9b:mobile/Sources/OortMobile/FrameworkImport.swift beb81a9b:mobile/Sources/ShellHost/PlayHistoryStore.swift -->
Oort writes games, saves and play time to its folder in Files. App settings are stored separately. In **Settings › Data and saves**, choose **Folder for every game's data** or **Folder the saves follow**.

![The Settings page](../../media/ios/settings.en.webp)

## Sends
<!-- step sends code beb81a9b:mobile/PROVENANCE.md beb81a9b:mobile/Sources/OortMobile/Resources/Localizable.xcstrings -->
Oort has no account and sends no data directly. If you choose a shared folder, Oort can copy saves there. The signing tool contacts Apple using your account.

![The Settings page](../../media/ios/settings.en.webp)
