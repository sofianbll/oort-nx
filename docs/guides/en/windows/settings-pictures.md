---
title: A game’s pictures and information
system: windows
topic: settings-pictures
order: 9
minutes: 3
tried: Tested on a fresh GitHub machine with invented games, a simulated Steam client and simulated services. A player launched a game on their PC with alpha.1 but hasn’t done so with this version.
captures: pictures, pictures, online-asked, online-found, online-results, integrations-on
---

## Open the page
<!-- step open checked 7b5fad9f:apps/pc/tests/online.js 7b5fad9f:apps/pc/companion/Companion+Own.swift -->
In the game’s **Options**, choose **All settings**, then **Details and artwork**.

![An invented program’s pictures and information (picture in French)](../../media/windows/pictures.fr.webp)

## Choose your own pictures
<!-- step own checked 7b5fad9f:apps/pc/tests/steam.js 7b5fad9f:apps/pc/companion/Companion+Own.swift 7b5fad9f:apps/pc/tests/companion/OwnTests.swift -->
Choose **Cover**, **Icon**, **Background** or **Logo**, then a PNG, JPEG or WebP file. Oort copies it into its own folder without changing the original.

![An invented program’s pictures and information (picture in French)](../../media/windows/pictures.fr.webp)

## Look online, if you say yes
<!-- step ask checked 7b5fad9f:apps/pc/tests/online.js 7b5fad9f:apps/pc/companion/Online.swift -->
If you agree, Oort checks the Steam store, Wikidata or Wikipedia. Depending on the service, a request can include the game’s name, Steam ID or your language. The Windows test uses fake services.

![The question before looking online (picture in French)](../../media/windows/online-asked.fr.webp)

## See what was found
<!-- step found checked 7b5fad9f:apps/pc/tests/online.js 7b5fad9f:apps/pc/companion/Online.swift -->
Oort shows the cover, description, year and genres it finds. If Wikipedia rejects the requests, Oort keeps the results it already has.

![The invented program, with what was found](../../media/windows/online-found.en.webp)

## Correct it
<!-- step right checked 7b5fad9f:apps/pc/tests/online.js 7b5fad9f:apps/pc/companion/Online.swift -->
Open **Information online** and choose the right game. **None of these** removes that game’s online results and stops automatic lookups for it.

![Choosing the right game (picture in French)](../../media/windows/online-results.fr.webp)

## Turn it off or erase it
<!-- step off checked 7b5fad9f:apps/pc/tests/online.js 7b5fad9f:apps/pc/companion/Online.swift -->
In **Settings › Integrations › All integrations › Game information online**, turn off the lookup. Choose **Delete what was found online** if it appears, then confirm with **Delete**. Your own pictures stay.

![Settings › Integrations, information online on (picture in French)](../../media/windows/integrations-on.fr.webp)
