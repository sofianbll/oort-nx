---
title: What Oort reads, writes and sends
system: mac
topic: data
order: 15
minutes: 3
tried: Automated checks used invented games. We did not launch a real game, transfer files on Google Drive or use a real controller with this version.
captures: settings-integrations, settings-storage, settings-about, settings-cloud
---

## Reads
<!-- step reads code 7b5fad9f:docs/how-it-works/steam.md 7b5fad9f:docs/how-it-works/architecture.md -->
Oort reads the folders you choose. It reads Steam lists on first launch to suggest adding Steam as a source, and scans them again if you enable it. To build on this Mac, it reads the game files and keys it needs.

![Settings › Integrations](../../media/mac/settings-integrations.en.webp)

## Writes
<!-- step writes code 7b5fad9f:docs/how-it-works/architecture.md 7b5fad9f:core/OortLibrary/App/AppDataProfile.swift -->
Oort writes to `~/Library/Application Support/Oort NX` and saves the apps it builds, along with their settings and mods. It does not change Steam files. File permissions restrict access to the copy of your keys to your macOS account.

![Settings › Storage](../../media/mac/settings-storage.en.webp)

## Sends automatically
<!-- step alone code 7b5fad9f:core/OortLibrary/Resources/Localizable.xcstrings 7b5fad9f:docs/how-it-works/architecture.md -->
By default, Oort checks GitHub for updates; it checks GameBanana for mods when you open a Switch game’s page. To look up pictures, ratings and descriptions, it uses the game’s name or ID and sometimes the language. It checks public sources such as Nlib, GameTDB, Steam, Wikidata and Wikipedia.

![Settings › About in a 0.6.2 development build, with manual checks only](../../media/mac/settings-about.en.webp)

## Sends at your request
<!-- step asked code 7b5fad9f:core/OortLibrary/Resources/Localizable.xcstrings 7b5fad9f:PLAYER-GUIDE.md -->
Google Drive, Nextendo, SteamGridDB and IGDB are optional. Oort uses the account or credentials you set up for these services. Building sends no game file and no key.

![Settings › Cloud library](../../media/mac/settings-cloud.en.webp)
