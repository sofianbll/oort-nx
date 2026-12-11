# Files from NX2Apple

[NX2Apple](https://github.com/LNPANDY/NX2Apple) at `a79d397`, MIT, Copyright (c) 2026 seedds, jhaizhou, LNPANDY and NX2Apple contributors. The licence text is in the root `NOTICE`.
`mobile/scripts/import_nx2apple.py <checkout>` writes these files and this list. The SHA-256 is the original file's.
No view of NX2Apple's is here: the screens are Oort NX's (`Sources/OortMobile`). French says "tu" (`scripts/french_tu.py`).
Also from NX2Apple, outside the table (each carries its own origin line or note): `App/OortApp.swift` and `App/project.yml` (adapted by hand), `Sources/ShellHost/GameProblem.swift` (adapted from `HostText.swift`) and `Tests/ShellHostTests/Fixtures/` (copied as is; see its `README.md`).

| File | From | SHA-256 | Change |
|---|---|---|---|
| `App/SegSnap.h` | `frontend-ios/Shell/App/SegSnap.h` | `eb3f4acda36d` | As is. |
| `App/ShellEngine.h` | `frontend-ios/Shell/App/ShellEngine.h` | `e5eec8b920be` | As is. |
| `App/ShellGlue.h` | `frontend-ios/Shell/App/ShellGlue.h` | `da062b187f34` | As is. |
| `App/ShellMain.m` | `frontend-ios/Shell/App/ShellMain.m` | `86fc860d069d` | The Swift module is OortNX. Names and addresses are Oort NX's. |
| `App/ShellOrientation.h` | `frontend-ios/Shell/App/ShellOrientation.h` | `ac51f23fdcec` | As is. |
| `App/ShellShortcuts.swift` | `frontend-ios/Shell/App/ShellShortcuts.swift` | `98d6ce470959` | Names and addresses are Oort NX's. |
| `App/ShellSnap.h` | `frontend-ios/Shell/App/ShellSnap.h` | `cc28ad9d0bd1` | As is. |
| `Sources/ShellControllers/GamepadAdapter.swift` | `frontend-ios/Sources/ShellControllers/GamepadAdapter.swift` | `df68d1817510` | As is. |
| `Sources/ShellControllers/PadMapping.swift` | `frontend-ios/Sources/ShellControllers/PadMapping.swift` | `ed2a89fd9bca` | L and R change the tab. Y searches the games. X opens the game's page; the options stay on Menu (+). |
| `Sources/ShellHost/BackupExclusion.swift` | `frontend-ios/Sources/ShellHost/BackupExclusion.swift` | `e17a7023aaa6` | As is. |
| `Sources/ShellHost/BookmarkStore.swift` | `frontend-ios/Sources/ShellHost/BookmarkStore.swift` | `5215443094cd` | As is. |
| `Sources/ShellHost/CheatFilePicker.swift` | `frontend-ios/Sources/ShellHost/CheatFilePicker.swift` | `82f6dabe836a` | As is. |
| `Sources/ShellHost/CheatFuseGuard.swift` | `frontend-ios/Sources/ShellHost/CheatFuseGuard.swift` | `6003cfde02d7` | As is. |
| `Sources/ShellHost/CloudSaveSyncCheck.swift` | `frontend-ios/Sources/ShellHost/CloudSaveSyncCheck.swift` | `4b8e9a81dfb1` | As is. |
| `Sources/ShellHost/DataFolderDiagnostics.swift` | `frontend-ios/Sources/ShellHost/DataFolderDiagnostics.swift` | `48bdea59fb74` | As is. |
| `Sources/ShellHost/DataParts.swift` | `frontend-ios/Sources/ShellHost/DataParts.swift` | `c8e47d9fee99` | As is. |
| `Sources/ShellHost/DeepLinkRouter.swift` | `frontend-ios/Sources/ShellHost/DeepLinkRouter.swift` | `23c211df45eb` | Names and addresses are Oort NX's. |
| `Sources/ShellHost/EngineLaunchPlan.swift` | `frontend-ios/Sources/ShellHost/EngineLaunchPlan.swift` | `a22f37e2160b` | Names and addresses are Oort NX's. |
| `Sources/ShellHost/FolderPicker.swift` | `frontend-ios/Sources/ShellHost/FolderPicker.swift` | `c5519b99546e` | As is. |
| `Sources/ShellHost/GameBannerStore.swift` | `frontend-ios/Sources/ShellHost/GameBannerStore.swift` | `1f9c54e6982a` | Oort NX mobile makes no network request: downloaded banners are left out. |
| `Sources/ShellHost/GameCatalogue.swift` | `frontend-ios/Sources/ShellHost/GameCatalogue.swift` | `679326dd98cc` | A state says what works on this device: a copy prepared for this version, a newer iOS, the game added again. Names and addresses are Oort NX's. |
| `Sources/ShellHost/GameCheatsStore.swift` | `frontend-ios/Sources/ShellHost/GameCheatsStore.swift` | `5a277549a61c` | As is. |
| `Sources/ShellHost/GameDeletion.swift` | `frontend-ios/Sources/ShellHost/GameDeletion.swift` | `29653bd6e289` | As is. |
| `Sources/ShellHost/GameDirectoryWatcher.swift` | `frontend-ios/Sources/ShellHost/GameDirectoryWatcher.swift` | `55e09c3df139` | Names and addresses are Oort NX's. |
| `Sources/ShellHost/GameEnvFileSync.swift` | `frontend-ios/Sources/ShellHost/GameEnvFileSync.swift` | `112154162317` | As is. |
| `Sources/ShellHost/GameLauncher.swift` | `frontend-ios/Sources/ShellHost/GameLauncher.swift` | `114a1aa5f9cc` | Names and addresses are Oort NX's. |
| `Sources/ShellHost/GameManifest.swift` | `frontend-ios/Sources/ShellHost/GameManifest.swift` | `9dd9a5a04362` | The words are English; ShellHost says them in the player's language. |
| `Sources/ShellHost/GameMods.swift` | `frontend-ios/Sources/ShellHost/GameMods.swift` | `f2d60826f05f` | As is. |
| `Sources/ShellHost/GamePadMapStore.swift` | `frontend-ios/Sources/ShellHost/GamePadMapStore.swift` | `cd5590e8b1be` | As is. |
| `Sources/ShellHost/GameSettingsStore.swift` | `frontend-ios/Sources/ShellHost/GameSettingsStore.swift` | `52ebda9778af` | Names and addresses are Oort NX's. |
| `Sources/ShellHost/HomeScreenShortcutSupport.swift` | `frontend-ios/Sources/ShellHost/HomeScreenShortcutSupport.swift` | `1d06313a8e95` | The floating Picture in Picture guide is left out; the shortcut itself stays. |
| `Sources/ShellHost/HostText.swift` | `frontend-ios/Sources/ShellHost/HostText.swift` | `3c73c45d203e` | The words are English; ShellHost says them in the player's language. Names and addresses are Oort NX's. |
| `Sources/ShellHost/LauncherProfile.swift` | `frontend-ios/Sources/ShellHost/LauncherProfile.swift` | `ac1cd7679811` | The words are English; ShellHost says them in the player's language. |
| `Sources/ShellHost/LibraryOrder.swift` | `frontend-ios/Sources/ShellHost/LibraryOrder.swift` | `f30d2d827f5d` | A state says what works on this device: a copy prepared for this version, a newer iOS, the game added again. |
| `Sources/ShellHost/LogReader.swift` | `frontend-ios/Sources/ShellHost/LogReader.swift` | `a5eaf78009c3` | As is. |
| `Sources/ShellHost/LooseRomfsClaimer.swift` | `frontend-ios/Sources/ShellHost/LooseRomfsClaimer.swift` | `a69162481cc6` | As is. |
| `Sources/ShellHost/PlayHistoryStore.swift` | `frontend-ios/Sources/ShellHost/PlayHistoryStore.swift` | `57599f98c631` | As is. |
| `Sources/ShellHost/ProvisioningProfile.swift` | `frontend-ios/Sources/ShellHost/ProvisioningProfile.swift` | `7118780fa6c1` | Names and addresses are Oort NX's. |
| `Sources/ShellHost/Resources/Localizable.xcstrings` | `frontend-ios/Sources/ShellHost/Resources/Localizable.xcstrings` | `generated` | 145 texts. Names are Oort NX's, and the words of `scripts/oort_words.json`. |
| `Sources/ShellHost/RomfsIdentity.swift` | `frontend-ios/Sources/ShellHost/RomfsIdentity.swift` | `bf4cde821c73` | As is. |
| `Sources/ShellHost/RomfsLanguages.swift` | `frontend-ios/Sources/ShellHost/RomfsLanguages.swift` | `fe251df87da7` | As is. |
| `Sources/ShellHost/ShaderResources.swift` | `frontend-ios/Sources/ShellHost/ShaderResources.swift` | `a8d5bf98dde4` | As is. |
| `Sources/ShellHost/ShellHostModel+Cheats.swift` | `frontend-ios/Sources/ShellHost/ShellHostModel+Cheats.swift` | `daa9a9999c76` | As is. |
| `Sources/ShellHost/ShellHostModel+PlayHistory.swift` | `frontend-ios/Sources/ShellHost/ShellHostModel+PlayHistory.swift` | `7c72c1d94807` | As is. |
| `Sources/ShellHost/ShellHostModel.swift` | `frontend-ios/Sources/ShellHost/ShellHostModel.swift` | `8cf6ee490256` | Oort NX mobile makes no network request: downloaded banners are left out. Signing a game on the device with the player's own certificate is left out. The floating Picture in Picture guide is left out; the shortcut itself stays. Nothing is read while a game runs; a hardware keyboard sends the same actions. A controller's player number is said in the player's language. A state says what works on this device: a copy prepared for this version, a newer iOS, the game added again. Names and addresses are Oort NX's. |
| `Sources/ShellHost/ShellInGameMenu.swift` | `frontend-ios/Sources/ShellHost/ShellInGameMenu.swift` | `a9d2620cb1f9` | As is. |
| `Sources/ShellHost/X509Certificate.swift` | `frontend-ios/Sources/ShellHost/SideloadCertificateStore.swift` | `8e8a3e5d8ee2` | Signing a game on the device with the player's own certificate is left out. Only the certificate reader stays, to check who signed a game. |
| `Sources/ShellModel/PadMap.swift` | `frontend-ios/Sources/ShellUI/PadMap.swift` | `e9b236ef23a7` | As is. |
| `Sources/ShellModel/Resources/Localizable.xcstrings` | `frontend-ios/Sources/ShellUI/Resources/Localizable.xcstrings` | `generated` | 464 texts. Names are Oort NX's, and the words of `scripts/oort_words.json`. |
| `Sources/ShellModel/ShellArtwork.swift` | `frontend-ios/Sources/ShellUI/ShellArtwork.swift` | `dc239b70c97d` | Read by Oort NX's screens. |
| `Sources/ShellModel/ShellCheatsModels.swift` | `frontend-ios/Sources/ShellUI/ShellCheatsModels.swift` | `ca5cea910b8f` | As is. |
| `Sources/ShellModel/ShellFormat.swift` | `frontend-ios/Sources/ShellUI/ShellFormat.swift` | `ebbe2d2066c2` | As is. |
| `Sources/ShellModel/ShellInputs.swift` | `frontend-ios/Sources/ShellUI/ShellInputs.swift` | `1f344404fded` | Signing a game on the device with the player's own certificate is left out. L and R change the tab. Y searches the games. X opens the game's page; the options stay on Menu (+). A state says what works on this device: a copy prepared for this version, a newer iOS, the game added again. |
| `Sources/ShellModel/ShellSettingsStore.swift` | `frontend-ios/Sources/ShellUI/ShellSettingsStore.swift` | `3d9eeabbd8ea` | As is. |
| `Sources/ShellModel/TouchLayout.swift` | `frontend-ios/Sources/ShellUI/TouchLayout.swift` | `3a8fe3068d3e` | As is. |
| `Sources/ShellModel/TouchPadGeometry.swift` | `frontend-ios/Sources/ShellUI/TouchPadGeometry.swift` | `b8fb992ab439` | As is. |
| `Tests/ShellControllersTests/PadMappingTests.swift` | `frontend-ios/Tests/ShellControllersTests/PadMappingTests.swift` | `df62d8733b51` | L and R change the tab. X opens the game's page; the options stay on Menu (+). Y searches the games. |
| `Tests/ShellHostTests/BackupExclusionTests.swift` | `frontend-ios/Tests/ShellHostTests/BackupExclusionTests.swift` | `6335459607b6` | As is. |
| `Tests/ShellHostTests/BookmarkStoreTests.swift` | `frontend-ios/Tests/ShellHostTests/BookmarkStoreTests.swift` | `eb3e6799eba7` | As is. |
| `Tests/ShellHostTests/CatalogueStateTests.swift` | `frontend-ios/Tests/ShellHostTests/CatalogueStateTests.swift` | `37b8e36b274d` | A state says what works on this device: a copy prepared for this version, a newer iOS, the game added again. |
| `Tests/ShellHostTests/CheatFuseGuardTests.swift` | `frontend-ios/Tests/ShellHostTests/CheatFuseGuardTests.swift` | `6c595cb1b548` | As is. |
| `Tests/ShellHostTests/DataPartsTests.swift` | `frontend-ios/Tests/ShellHostTests/DataPartsTests.swift` | `683af6f4badf` | As is. |
| `Tests/ShellHostTests/DeepLinkRouterTests.swift` | `frontend-ios/Tests/ShellHostTests/DeepLinkRouterTests.swift` | `e7bdd28a0c36` | The floating Picture in Picture guide is left out; the shortcut itself stays. Their project file has no test here. Names and addresses are Oort NX's. |
| `Tests/ShellHostTests/EngineLaunchPlanTests.swift` | `frontend-ios/Tests/ShellHostTests/EngineLaunchPlanTests.swift` | `85f6eaf63322` | As is. |
| `Tests/ShellHostTests/FolderPickAnswerTests.swift` | `frontend-ios/Tests/ShellHostTests/FolderPickAnswerTests.swift` | `d26aa40c3925` | As is. |
| `Tests/ShellHostTests/FrameworkCatalogueTests.swift` | `frontend-ios/Tests/ShellHostTests/FrameworkCatalogueTests.swift` | `d0746cc6f719` | As is. |
| `Tests/ShellHostTests/FrameworkTestSupport.swift` | `frontend-ios/Tests/ShellHostTests/FrameworkTestSupport.swift` | `cec307178c39` | As is. |
| `Tests/ShellHostTests/GameCheatsStoreTests.swift` | `frontend-ios/Tests/ShellHostTests/GameCheatsStoreTests.swift` | `fea633a8956e` | Signing a game on the device with the player's own certificate is left out. |
| `Tests/ShellHostTests/GameDeletionTests.swift` | `frontend-ios/Tests/ShellHostTests/GameDeletionTests.swift` | `c9526262777b` | As is. |
| `Tests/ShellHostTests/GameEnvSettingsSyncTests.swift` | `frontend-ios/Tests/ShellHostTests/GameEnvSettingsSyncTests.swift` | `9023c71abf69` | As is. |
| `Tests/ShellHostTests/LauncherTests.swift` | `frontend-ios/Tests/ShellHostTests/LauncherTests.swift` | `e40075430ae0` | Names and addresses are Oort NX's. |
| `Tests/ShellHostTests/LiveJoinAndWatchTests.swift` | `frontend-ios/Tests/ShellHostTests/LiveJoinAndWatchTests.swift` | `21e61b961d90` | As is. |
| `Tests/ShellHostTests/LooseRomfsClaimTests.swift` | `frontend-ios/Tests/ShellHostTests/LooseRomfsClaimTests.swift` | `23b098e21570` | As is. |
| `Tests/ShellHostTests/ParsingTests.swift` | `frontend-ios/Tests/ShellHostTests/ParsingTests.swift` | `06aae6d27c31` | As is. |
| `Tests/ShellHostTests/PartialImageTests.swift` | `frontend-ios/Tests/ShellHostTests/PartialImageTests.swift` | `4651cc0b7931` | As is. |
| `Tests/ShellHostTests/PictureFitTests.swift` | `frontend-ios/Tests/ShellHostTests/PictureFitTests.swift` | `7b51d5410a41` | As is. |
| `Tests/ShellHostTests/PlayHistoryTests.swift` | `frontend-ios/Tests/ShellHostTests/PlayHistoryTests.swift` | `fc9fe58cfb50` | As is. |
| `Tests/ShellHostTests/RomfsLanguagesTests.swift` | `frontend-ios/Tests/ShellHostTests/RomfsLanguagesTests.swift` | `c22ba3af7013` | A test that reads another file of NX2Apple's repository is left out. |
| `Tests/ShellHostTests/SettingsTests.swift` | `frontend-ios/Tests/ShellHostTests/SettingsTests.swift` | `2ceeeb6893c5` | As is. |
| `Tests/ShellHostTests/ShaderResourcesTests.swift` | `frontend-ios/Tests/ShellHostTests/ShaderResourcesTests.swift` | `37cbd2e3e709` | A state says what works on this device: a copy prepared for this version, a newer iOS, the game added again. |
| `Tests/ShellHostTests/ShellDataFolderTests.swift` | `frontend-ios/Tests/ShellHostTests/ShellDataFolderTests.swift` | `f7ffa03f3a33` | As is. |
| `Tests/ShellHostTests/ShellHostModelTests.swift` | `frontend-ios/Tests/ShellHostTests/ShellHostModelTests.swift` | `a890ad6babe7` | A test that reads another file of NX2Apple's repository is left out. A state says what works on this device: a copy prepared for this version, a newer iOS, the game added again. |
| `Tests/ShellHostTests/ShellHostSettingsRefreshTests.swift` | `frontend-ios/Tests/ShellHostTests/ShellHostSettingsRefreshTests.swift` | `a76182221473` | As is. |
| `Tests/ShellHostTests/ShellInGameMenuTests.swift` | `frontend-ios/Tests/ShellHostTests/ShellInGameMenuTests.swift` | `171d2f96b5ab` | As is. |
| `Tests/ShellHostTests/ShellSettingsStoreTests.swift` | `frontend-ios/Tests/ShellHostTests/ShellSettingsStoreTests.swift` | `2ae6d049df82` | As is. |
| `Tests/ShellHostTests/TestDefaults.swift` | `frontend-ios/Tests/ShellHostTests/TestDefaults.swift` | `8fda564d9162` | As is. |
| `Tests/ShellHostTests/TestDefaultsTests.swift` | `frontend-ios/Tests/ShellHostTests/TestDefaultsTests.swift` | `457b8ad94895` | A test that reads another file of NX2Apple's repository is left out. |
| `Tests/ShellHostTests/TestSupport.swift` | `frontend-ios/Tests/ShellHostTests/TestSupport.swift` | `0bcd740597d9` | Oort NX mobile makes no network request: downloaded banners are left out. Oort NX mobile makes no network request: downloaded banners are left out. Signing a game on the device with the player's own certificate is left out. |
