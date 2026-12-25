import Foundation

/// The pictures of an app of this Mac are the player's, kept by Oort NX: the app's own files are never written. Each
/// place reads its own (`LibraryArtworkRole.slot`), and the app's icon stands in where there is none.
extension ArtworkPicks {
    /// The screenshots kept beside those pictures, `screen-0.jpg` onwards, as `ArtworkStore` names them.
    public func macAppScreenshots(key: String) -> [URL] {
        let folder = directory.appendingPathComponent(ArtworkStore.folderName(for: key))
        return Array((0..<6).lazy.map { folder.appendingPathComponent("screen-\($0).jpg") }
            .prefix { FileManager.default.fileExists(atPath: $0.path) })
    }

    /// An app of this Mac used to have one picture, kept as its cover and shown everywhere. It becomes the icon too,
    /// once for this folder: the marker keeps a later cover, or an icon taken back, from being copied over again.
    public func separateMacAppIcons() {
        let files = FileManager.default
        let marker = directory.appendingPathComponent("mac-icons-separated")
        guard !files.fileExists(atPath: marker.path) else { return }
        do {
            try files.createDirectory(at: directory, withIntermediateDirectories: true)
            var copied = false
            for key in try files.contentsOfDirectory(atPath: directory.path) where MacShortcutRecord.isKey(key) {
                guard url(titleID: key, slot: .icon) == nil, let cover = url(titleID: key, slot: .cover),
                      let picture = try? Data(contentsOf: cover) // ignored: a picture that cannot be read shows nowhere either
                else { continue }
                let icon = "\(ArtworkSlot.icon.kind.rawValue).\(cover.pathExtension)"
                try picture.write(to: cover.deletingLastPathComponent().appendingPathComponent(icon), options: .atomic)
                copied = true
            }
            try Data().write(to: marker, options: .atomic)
            if copied { touch() }
        } catch {
            // Without its marker the copy starts again next time; until then the app's own icon shows.
        }
    }
}
