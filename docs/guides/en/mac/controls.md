---
title: Controller and keyboard
system: mac
topic: controls
order: 8
version: 0.5.0-beta.3
minutes: 4
tried: Checked automatically with invented games. No real game started, no real Drive transfer and no real controller with this version.
captures: hints-keyboard, settings-controllers, settings-controllers, settings-controllers
---

## The useful buttons
<!-- step keys checked 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_keymap_screens.py 7b5fad9f:docs/how-it-works/keymap.md -->
Reminders are at the bottom of the screen.

| Action | Xbox | Switch | PlayStation | Keyboard |
|---|---|---|---|---|
| Play, select | A | A | Cross | Return |
| Back | B | B | Circle | Escape |
| Details | X | X | Square | X |
| Search | Y | Y | Triangle | ⌘F |
| Game options | Menu | + | Options | Y |
| Change view (grid or spotlight) | View | − | Touchpad | V |
| Previous, next tab | LB / RB | L / R | L1 / R1 | Q / E |
| Sort | Right stick | Right stick | R3 | F3 |
| Control center | Hold Menu | Hold + | Hold Options | ⇧⌘K |
| Settings | Hold Guide | Hold Home | Hold PS | ⌘, |

![The keyboard reminders, at the bottom of the screen](../../media/mac/hints-keyboard.en.webp)

## Two layouts
<!-- step layout code 7b5fad9f:docs/how-it-works/keymap.md 7b5fad9f:core/OortLibrary/Settings/SettingsCatalog.swift -->
This table is the **Oort** layout. An earlier profile keeps **Arcane**, where settings are on held Menu: **Settings › Controllers › Controller layout**.

![Settings › Controllers](../../media/mac/settings-controllers.en.webp)

## The Home button
<!-- step home code 7b5fad9f:docs/how-it-works/keymap.md 7b5fad9f:apps/mac/OortMac/Views/Settings/SettingsControllersSection.swift -->
If macOS keeps it, Oort says so once. In **Settings › Controllers**, the **Home Button Overrides** row has **Open System Settings** for that macOS setting. This button shows only when macOS keeps Home.

![Settings › Controllers](../../media/mac/settings-controllers.en.webp)

## Try your controller
<!-- step see checked 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_controller_identity.py 7b5fad9f:apps/mac/OortMac/Views/OortUI/OortControllerView.swift -->
In **Settings › Controllers**, it is drawn in dots and lights what you press. Not tried with a real controller in this version.

![Settings › Controllers](../../media/mac/settings-controllers.en.webp)
