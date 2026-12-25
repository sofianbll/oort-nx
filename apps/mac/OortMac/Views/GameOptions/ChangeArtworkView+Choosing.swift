import SwiftUI
import AppKit
import ImageIO
import UniformTypeIdentifiers
import OortLibrary

/// Choosing a tile, a browsed image or a file, and saving it as the player's pick.
extension ChangeArtworkView {
    // MARK: - Choosing

    func choose(_ tile: Tile) {
        message = nil
        switch tile {
        case .automatic:
            guard hasPick || slot == .icon else { return }
            if hasPick {
                do { try subject.removeArtwork(slot, viewModel: viewModel) } catch {
                    message = error.localizedDescription
                    SoundEffectService.shared.play(.error)
                    return
                }
            }
            applied()
            if slot == .icon, let macApp { appIcon.appIconPickChanged(for: macApp, removed: true) }
        case .iconLocation:
            guard let macApp else { return }
            editingIconLocation = true
            appIconFocus = appIcon.usesIconOnMac(for: macApp) ? .onMac : .onlyHere
            askAppIcon = true
            SoundEffectService.shared.play(.click)
        case .yourPick:
            SoundEffectService.shared.play(.click)
        case .art(let item):
            if browsing != nil { chooseBrowsed(item) } else { save(item.art.data) }
        case .browse(let source):
            SoundEffectService.shared.play(.click)
            mainFocus = focus
            if source.needsKey && !viewModel.hasSteamGridDBKey {
                pendingBrowse = source
                viewModel.isEditingSteamGridDBKey = true
            } else {
                openBrowse(source)
            }
        case .file:
            SoundEffectService.shared.play(.click)
            chooseFile()
        }
    }

    /// Downloads the full image, saves it and returns to the grid with it as Your pick.
    private func chooseBrowsed(_ item: Found) {
        guard !downloading, let source = browsing else { return }
        downloading = true
        SoundEffectService.shared.play(.click)
        Task { @MainActor in
            let data = await ArtworkCandidates.chosenData(item.art)
            downloading = false
            // Another tab since: the picture was not chosen for that place.
            guard browsing == source, item.art.candidate.slot == slot else { return }
            guard let data else {
                message = L10n.format("The full image could not be downloaded from %@. Try again.", [String(describing: source.title)])
                SoundEffectService.shared.play(.error)
                return
            }
            closeBrowse()
            save(data, source: source.title)
        }
    }

    private func save(_ data: Data, source: String? = nil) {
        do {
            try subject.saveArtwork(data, slot: slot, source: source, viewModel: viewModel)
            applied()
            // The check moves to Your pick, second in the grid.
            focus = 1
            iconPicked()
        } catch {
            message = error.localizedDescription
            SoundEffectService.shared.play(.error)
        }
    }

    /// Screens reload their art from the new revision; decoded copies of the old art go.
    private func applied() {
        if let macApp { GameArtLoader.shared.forget(macApp) }
        SoundEffectService.shared.play(.click)
    }

    private func chooseFile() {
        let slot = slot
        Self.chooseArtworkFile(slot: slot, name: subject.name) { result in
            guard slot == self.slot else { return }
            do { save(try result.get()) } catch {
                message = error.localizedDescription
                SoundEffectService.shared.play(.error)
            }
        }
    }

    @MainActor static func chooseArtworkFile(slot: ArtworkSlot, name: String, completion: @escaping (Result<Data, Error>) -> Void) {
        OortFilePickerPresentation.open(.images, title: slot.title,
                                        message: L10n.format("Choose a %@ for %@.", [slot.title.lowercased(), name])) { urls in
            guard let url = urls.first else { return }
            completion(Result { try Data(contentsOf: url) }.mapError { _ in ArtworkFileReadError.unreadable })
        }
    }

    private enum ArtworkFileReadError: LocalizedError {
        case unreadable
        var errorDescription: String? { L10n.text("That file could not be read.") }
    }
}
