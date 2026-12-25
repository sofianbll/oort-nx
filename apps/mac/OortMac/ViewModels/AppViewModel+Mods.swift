import AppKit
import OortLibrary
import NxnativeAdapter

/// Mods: the game's RomFS and ExeFS folders, their order and on/off state, and the RomFS overlay the game reads.
extension AppViewModel {
    /// Nil when the game's app has no valid title ID.
    func modStore(for game: PortedGame) -> ModStore? {
        guard let titleID = CheatLocator.titleID(appURL: game.url, fallback: game.titleId) else { return nil }
        let support = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return ModStore(supportFolder: support.appendingPathComponent("nxnative/\(titleID)"),
                        recordsFile: AppData.supportRoot.appendingPathComponent("mods/\(titleID).json"),
                        titleID: titleID,
                        canWrite: { RunningGameMonitor.runningApplication(for: game) == nil },
                        trash: OortSystem.trash,
                        allowsAutomaticMaintenance: !AppData.profile.isDevelopment)
    }

    func modsRowValue(for game: PortedGame) -> String {
        guard let store = modStore(for: game) else { return L10n.text("None") }
        if store.codeModsNeedRebuild(app: game.url, build: game.lastBuild) { return L10n.text("Rebuild") }
        let mods = store.mods()
        return ModStore.rowValue(on: mods.filter(\.isOn).count, total: mods.count)
    }

    /// Before a game goes online with Nextendo: which code mods that turns off, and the way to keep them.
    /// `launch` resumes the same Play; Cancel changes nothing.
    @MainActor func showCodeModsOff(_ off: CodeModsOffOnline, before game: PortedGame, settings: NXNativeGameSettings,
                                    launch: @escaping () -> Void) {
        let which = off.names.count == 1 ? L10n.format("“%@” does not work with Nextendo.", [off.names[0]])
            : L10n.format("%lld code mods do not work with Nextendo.", [off.names.count])
        let lines = [which] + (off.leavesOthersOn ? [L10n.text("Your other mods stay on.")] : [])
        showSettingsNotice(SettingsNotice(
            title: L10n.text("Your code mods are off online"), message: "",
            blocks: lines.map(SettingsNotice.Block.paragraph),
            retry: { [weak self] in
                self?.runtimeSettings.keepCodeModsAnswer(off.set, for: game)
                launch()
            },
            actionTitle: "Play online", cancelTitle: "Cancel",
            // env.txt can hold the game online: no button promises what the file would undo.
            alternatives: !settings.canPlayOffline() ? [] : [("Play offline with my mods", { [weak self] in
                if self?.runtimeSettings.playOffline(game) == true { launch() }
            })],
            primaryFirst: true))
    }

    /// Runs a change; nil when it worked, otherwise the sentence to show.
    func performModChange(_ change: () throws -> Void) -> String? {
        do {
            try change()
            return nil
        } catch let error as ModStoreError {
            return Self.modMessage(error)
        } catch {
            return "The mods could not be saved: \(error.localizedDescription)"
        }
    }

    nonisolated static func modMessage(_ error: ModStoreError) -> String {
        switch error {
        case .notAllowed: return "Quit the game to change its mods."
        case .notAMod: return L10n.text("Not a mod: needs romfs or exefs patches.")
        case .colonInName(let name): return "Rename the folder \(name): its name can't contain ':'."
        case .overlayTooLong: return "Too many mods are on for one game. Turn one off first."
        case .invalidCodeMod(let name):
            return L10n.format("%@ needs an exefs folder with .pchtxt or .ips files only, without links.", [name])
        case .duplicateFolderName(let name):
            return L10n.format("File and code mods both use the folder name %@. Rename one folder.", [name])
        case .writeFailed(let reason): return "The mods could not be saved: \(reason)"
        }
    }
}
