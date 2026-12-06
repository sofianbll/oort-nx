---
title: A game’s pictures and information
system: linux
topic: settings-pictures
order: 9
version: 0.1.0-alpha.2
minutes: 3
tried: Tried on a fresh GitHub machine (Ubuntu 24.04), with invented games and an invented Steam. Never on a player’s computer.
captures: pictures, pictures, online-asked, online-found, online-results, integrations-on
---

## Open the page
<!-- step open code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Companion+Own.swift -->
On a game: **Options › Pictures and information**.

![An invented program’s pictures and information (picture in French) (captured on Windows)](../../media/windows/pictures.fr.webp)

## Choose your own pictures
<!-- step own code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Companion+Own.swift 7b5fad9f:apps/pc/tests/companion/OwnTests.swift -->
Cover, icon, background or logo: a PNG, JPEG or WebP file. It is copied into Oort’s folder; the original does not change.

![An invented program’s pictures and information (picture in French) (captured on Windows)](../../media/windows/pictures.fr.webp)

## Look online, if you say yes
<!-- step ask code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Online.swift -->
Oort sends the game’s name or its Steam number, and your language, to the Steam store, Wikidata and Wikipedia. Checked on Windows with invented services, never with the real ones.

![The question before looking online (picture in French) (captured on Windows)](../../media/windows/online-asked.fr.webp)

## See what was found
<!-- step found code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Online.swift -->
Cover, description, year and genres come by themselves. Wikipedia limits requests: it is mostly the Steam store that answers.

![The invented program, with what was found (captured on Windows)](../../media/windows/online-found.en.webp)

## Correct it
<!-- step right code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Online.swift -->
Wrong game? **Information online**, then the right one. **None of these** removes what came from the internet for that game.

![Choosing the right game (picture in French) (captured on Windows)](../../media/windows/online-results.fr.webp)

## Turn it off or erase it
<!-- step off code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Online.swift -->
**Settings › Integrations › All integrations › Game information online**: choose **Delete what was found online**, then turn it off. Your own pictures stay.

![Settings › Integrations, information online on (picture in French) (captured on Windows)](../../media/windows/integrations-on.fr.webp)
