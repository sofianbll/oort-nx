---
title: Controller and keyboard
system: windows
topic: controls
order: 7
minutes: 4
tried: Tested on a fresh GitHub machine with invented games, a simulated Steam client and simulated services. A player launched a game on their PC with alpha.1 but hasn’t done so with this version.
captures: home, prompts-playstation, search-pad, settings-controllers
---

## The useful buttons
<!-- step keys checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/pad.js -->
Reminders show the available controls.

| Action | Xbox | Keyboard |
|---|---|---|
| Play, select | **A** | Enter |
| Back | **B** | Esc |
| Details | **X** | X |
| Search | **Y** | Y or Ctrl F |
| Collection or Spotlight | **View** | V |
| Change tab | **LB** / **RB** | Q / E |
| Sort and filter | Right stick | F3 |
| Options | **Menu** | M or Ctrl O |
| Settings | Hold **Home** if available | Ctrl , |
| Control center | **Home** if available, or hold **Menu** | Ctrl K or H |
| Full screen | | F11 |

![The home screen with invented games](../../media/windows/home.en.webp)

## Your controller
<!-- step prompts checked 7b5fad9f:apps/pc/ui/pads.js 7b5fad9f:apps/pc/tests/pad.js -->
Its name appears and the reminders use its Xbox, PlayStation or Nintendo button names. The test uses simulated controllers.

![The PlayStation reminders (picture in French)](../../media/windows/prompts-playstation.fr.webp)

## Type with a controller
<!-- step type checked 7b5fad9f:apps/pc/ui/app.js 7b5fad9f:apps/pc/tests/pad.js -->
Open search with your controller to bring up the on-screen keyboard. On an Xbox controller, **X** deletes the last character.

![The on-screen keyboard (picture in French)](../../media/windows/search-pad.fr.webp)

## Change the button names
<!-- step change checked 7b5fad9f:apps/pc/companion/SettingRows.swift -->
Choose **Settings › Controllers › Button names**. Change a game’s own controls in the game.

![Settings › Controllers](../../media/windows/settings-controllers.en.webp)
