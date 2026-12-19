/// A moment the interface sounds for. Each system plays it its own way: the Mac and the iPhone with `OortSynth` or a
/// sound pack, the Mac's older cues through `legacyCue` (OortLibrary).
public enum SoundPackEvent: String, CaseIterable, Sendable {
    case move, select, confirm, back, deny, open, close, play, resume, success, notification, boot, ambience
}
