---
title: Controller and keyboard
system: mac
topic: controls
order: 8
minutes: 4
tried: Automated checks used invented games. We did not launch a real game, transfer files on Google Drive or use a real controller with this version.
captures: hints-keyboard, settings-controllers, all-controllers, all-controllers, settings-controllers
---

## The useful buttons
<!-- step keys checked 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_keymap_screens.py 7b5fad9f:docs/how-it-works/keymap.md -->
Reminders appear in the library.

| Action | Xbox | Switch | PlayStation | Keyboard |
|---|---|---|---|---|
| Play, select | **A** | **A** | **Cross** | **Return** |
| Back | **B** | **B** | **Circle** | **Escape** |
| Details | **X** | **X** | **Square** | **X** |
| Search | **Y** | **Y** | **Triangle** | **⌘F** |
| Game options | **Menu** | **+** | **Options** | **Y** |
| Change view (grid or spotlight) | **View** | **−** | **Touchpad** | **V** |
| Previous, next tab | **LB** / **RB** | **L** / **R** | **L1** / **R1** | **Q** / **E** |
| Open the sort menu | Press right stick | Press right stick | **R3** | **S**, or **F3** if macOS allows it |
| Control center | Hold **Menu** | Hold **+** | Hold **Options** | **⇧⌘K** |
| Settings | Hold **Xbox** | Hold **Home** | Hold **PS** | **⌘,** |

![The keyboard reminders in the library](../../media/mac/hints-keyboard.en.webp)

## Two layouts
<!-- step layout code 7b5fad9f:docs/how-it-works/keymap.md 7b5fad9f:core/OortLibrary/Settings/SettingsCatalog.swift -->
This table shows the **Oort** layout. An older profile without a layout choice uses **Arcane**, where you hold **Menu** to open settings. Change layouts in **Settings › Controllers › Controller layout**.

![Settings › Controllers](../../media/mac/settings-controllers.en.webp)

## Several controllers, one character
<!-- step one-player checked d822c152:apps/mac/Tests/CatalogAppChecks/run_players_screen.py d822c152:apps/mac/OortMac/Views/Settings/SettingsControllersSection.swift -->
In **Settings › Controllers**, turn on **All controllers on player 1**. Every controller then plays for player 1. The switch is off by default.

![The switch “All controllers on player 1” in Settings › Controllers](../../media/mac/all-controllers.en.webp)

## The Home button
<!-- step home code 340ffb15:docs/how-it-works/keymap.md 7b5fad9f:apps/mac/OortMac/Views/Settings/SettingsControllersSection.swift 340ffb15:apps/mac/OortMac/Models/GamepadType.swift -->
If macOS reserves **Home**, Oort tells you once, then again each time macOS takes the button back. In **Settings › Controllers**, find **Home Button Overrides**. On macOS 27 or later, the row offers **Open System Settings** if the active controller has a **Home** button.

![The row “Home Button Overrides” in Settings › Controllers](../../media/mac/all-controllers.en.webp)

## Try your controller
<!-- step see checked 7b5fad9f:apps/mac/Tests/CatalogAppChecks/run_controller_identity.py 7b5fad9f:apps/mac/OortMac/Views/OortUI/OortControllerView.swift -->
In **Settings › Controllers**, the controller diagram lights up the buttons you press. Not tried with a real controller in this version.

![Settings › Controllers](../../media/mac/settings-controllers.en.webp)
