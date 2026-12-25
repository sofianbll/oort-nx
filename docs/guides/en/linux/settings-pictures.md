---
title: A game’s pictures and information
system: linux
topic: settings-pictures
order: 9
minutes: 3
tried: Tested on a fresh GitHub machine running Ubuntu 24.04, with invented games and a simulated Steam client. Never tested on a player’s computer.
captures: pictures, pictures, online-asked, online-found, online-results, integrations-on
---

## Open the page
<!-- step open code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Companion+Own.swift -->
In the game’s **Options**, choose **All settings**, then **Details and artwork**.

![An invented program’s pictures and information (picture in French) (captured on Windows)](../../media/windows/pictures.fr.webp)

## Choose your own pictures
<!-- step own code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Companion+Own.swift 7b5fad9f:apps/pc/tests/companion/OwnTests.swift -->
Choose **Cover**, **Icon**, **Background** or **Logo**, then a PNG, JPEG or WebP file. Oort copies it into its own folder without changing the original.

![An invented program’s pictures and information (picture in French) (captured on Windows)](../../media/windows/pictures.fr.webp)

## Look online, if you say yes
<!-- step ask code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Online.swift -->
If you agree, Oort checks the Steam store, Wikidata or Wikipedia. Depending on the service, a request can include the game’s name, Steam ID or your language. The Windows test uses fake services.

![The question before looking online (picture in French) (captured on Windows)](../../media/windows/online-asked.fr.webp)

## See what was found
<!-- step found code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Online.swift -->
Oort shows the cover, description, year and genres it finds. If Wikipedia rejects the requests, Oort keeps the results it already has.

![The invented program, with what was found (captured on Windows)](../../media/windows/online-found.en.webp)

## Correct it
<!-- step right code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Online.swift -->
Open **Information online** and choose the right game. **None of these** removes that game’s online results and stops automatic lookups for it.

![Choosing the right game (picture in French) (captured on Windows)](../../media/windows/online-results.fr.webp)

## Turn it off or erase it
<!-- step off code 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/companion/Online.swift -->
In **Settings › Integrations › All integrations › Game information online**, turn off the lookup. Choose **Delete what was found online** if it appears, then confirm with **Delete**. Your own pictures stay.

![Settings › Integrations, information online on (picture in French) (captured on Windows)](../../media/windows/integrations-on.fr.webp)
