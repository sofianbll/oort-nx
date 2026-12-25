import Foundation
import XCTest
@testable import OortLibrary

final class LocalProfileStoreTests: XCTestCase {
    func testSpotlightPlatformIsPerProfileAndGuestChoiceNeverWrites() throws {
        try withDirectory { url in
            let store = LocalProfileStore(directory: url, settings: .init(), name: "Host")
            let host = try XCTUnwrap(store.active)
            let other = LocalProfile(name: "Other", look: host.look)
            let guest = LocalProfile(name: "Guest", look: host.look)
            XCTAssertNil(host.spotlightPlatform)
            XCTAssertTrue(store.update(other))
            XCTAssertFalse(store.rememberSpotlightPlatform(.steam, for: .init(id: host.id, isGuest: false, blocksPlay: true)))
            XCTAssertTrue(store.rememberSpotlightPlatform(.steam, for: .init(id: host.id, isGuest: false, blocksPlay: false)))
            XCTAssertTrue(store.choose(other.id))
            XCTAssertNil(store.active?.spotlightPlatform)
            XCTAssertFalse(store.rememberSpotlightPlatform(.steam, for: .init(id: host.id, isGuest: false, blocksPlay: false)))
            XCTAssertTrue(store.rememberSpotlightPlatform(.macShortcut, for: .init(id: other.id, isGuest: false, blocksPlay: false)))
            let profilesURL = url.appendingPathComponent("profiles.json")
            let saved = try Data(contentsOf: profilesURL)
            XCTAssertTrue(store.beginGuest(guest))
            XCTAssertNil(store.active?.spotlightPlatform)
            XCTAssertTrue(store.rememberSpotlightPlatform(.steam, for: .init(id: guest.id, isGuest: true, blocksPlay: false)))
            XCTAssertEqual(store.active?.spotlightPlatform, .steam)
            XCTAssertEqual(try Data(contentsOf: profilesURL), saved)
            let reopened = LocalProfileStore(directory: url, settings: .init(), name: "Host")
            XCTAssertEqual(reopened.active?.spotlightPlatform, .macShortcut)
            XCTAssertTrue(reopened.choose(host.id))
            XCTAssertEqual(reopened.active?.spotlightPlatform, .steam)
        }
    }

    func testGuestDoesNotReplaceLastProfileOrShareFavorites() throws {
        try withDirectory { url in
            let store = LocalProfileStore(directory: url, settings: .init(), name: "Host")
            let host = try XCTUnwrap(store.active)
            let guest = LocalProfile(name: "Guest", avatar: LocalProfile.avatarCount - 1, look: host.look)
            let game = UUID()
            XCTAssertTrue(store.beginGuest(guest))
            XCTAssertTrue(store.toggleFavorite(game))
            XCTAssertEqual(store.active?.favorites, [game])
            XCTAssertEqual(store.profiles, [host])
            XCTAssertEqual(LocalProfileStore(directory: url, settings: .init(), name: "Host").active, host)
            XCTAssertTrue(store.choose(host.id))
            XCTAssertNil(store.guest)
            XCTAssertEqual(store.active?.favorites, [])
        }
    }

    func testLockedStartupAndIndependentPresencePreferences() throws {
        try withDirectory { url in
            let store = LocalProfileStore(directory: url, settings: .init(), name: "Host")
            let host = try XCTUnwrap(store.active)
            var locked = LocalProfile(name: "Locked", avatar: LocalProfile.avatarCount - 1, look: host.look)
            XCTAssertFalse(locked.setPIN("１２３４"))
            XCTAssertFalse(locked.setPIN("123"))
            XCTAssertTrue(locked.setPIN("0123"))
            XCTAssertFalse(locked.matchesPIN("1230"))
            XCTAssertTrue(locked.matchesPIN("0123"))
            XCTAssertFalse(locked.sharesPresence)
            locked.showsCurrentGame = true
            XCTAssertFalse(locked.sharesCurrentGame)
            locked.appearsOnline = true
            XCTAssertTrue(locked.sharesCurrentGame)
            XCTAssertTrue(store.update(locked))
            XCTAssertTrue(store.needsStartupPicker(.profile(locked.id)))
            XCTAssertEqual(store.startupSelection(.profile(locked.id)), locked.id)
            XCTAssertEqual(store.active?.id, host.id)
            XCTAssertTrue(store.choose(locked.id))
            let reopened = LocalProfileStore(directory: url, settings: .init(), name: "Host")
            XCTAssertTrue(reopened.needsStartupPicker(.last))
            XCTAssertTrue(reopened.active?.matchesPIN("0123") == true)
            XCTAssertTrue(locked.setPIN(nil))
            XCTAssertFalse(locked.isLocked)
        }
    }

    // If the digest is replaced with the PIN bytes, anyone reading the profile file can recover the code directly.
    func testProfileDoesNotPersistRawPINBytes() throws {
        struct SavedProfiles: Decodable {
            struct Profile: Decodable { let pinDigest: Data }
            let profiles: [Profile]
        }
        try withDirectory { url in
            let store = LocalProfileStore(directory: url, settings: .init(), name: "Local")
            var profile = try XCTUnwrap(store.active)
            let pin = "0427"
            XCTAssertTrue(profile.setPIN(pin))
            XCTAssertTrue(store.update(profile))

            let bytes = try Data(contentsOf: url.appendingPathComponent("profiles.json"))
            let saved = try JSONDecoder().decode(SavedProfiles.self, from: bytes)
            XCTAssertNotEqual(try XCTUnwrap(saved.profiles.first).pinDigest, Data(pin.utf8))
        }
    }

    // profiles.json exactly as Oort NX 0.6.4 wrote it, before profiles knew controllers. Alexis has no PIN, Sam's is 0427.
    private let profilesFrom064 = #"{"originalID":"2B185D53-4D55-4424-A5BD-6FEF0396DD02","profiles":[{"id":"2B185D53-4D55-4424-A5BD-6FEF0396DD02","name":"Alexis","avatar":0,"createdAt":780000000,"favorites":[],"initialName":"Alex","look":{"sizing":"fill","theme":"oort","order":[]},"gamepadLayout":"oort"},{"id":"5A3E0000-0000-4000-8000-000000000002","spotlightPlatform":"steam","pageCards":{"order":["recent","achievements","friends","week","mostPlayed","resume","neverPlayed"],"hidden":[]},"showsCurrentGame":false,"avatar":3,"createdAt":780000001,"portrait":"AQID\/\/4=","look":{"wallpaper":"Custom\/One","order":["card:activity"],"sizing":"fill","theme":"oort"},"gamepadLayout":"arcane","pinDigest":"rUU6iizq9obQG1BO6Msq7Hc1bPs+rLyguFNvvCDSlKk=","appearsOnline":true,"name":"Sam","favorites":["FA000000-0000-4000-8000-000000000001"]}],"activeID":"5A3E0000-0000-4000-8000-000000000002"}"#

    private struct SavedProfiles: Decodable, Equatable {
        let originalID: UUID
        let activeID: UUID
        let profiles: [[String: CatalogJSON]]

        init(_ url: URL) throws {
            self = try JSONDecoder().decode(Self.self, from: Data(contentsOf: url.appendingPathComponent("profiles.json")))
        }
    }

    private func pad(_ stableID: String?) -> ConnectedPlayerController {
        .init(id: UUID().uuidString, stableID: stableID, modelKey: "pad")
    }

    // An older profile must open with every value, and stay the same file until something in it really changes.
    func testProfilesFrom064KeepEveryValueWhenTheFirstControllerIsRemembered() throws {
        try withDirectory { url in
            let file = url.appendingPathComponent("profiles.json")
            try Data(profilesFrom064.utf8).write(to: file)
            let before = try SavedProfiles(url)
            let store = LocalProfileStore(directory: url, settings: .init(), name: "Unused")
            XCTAssertFalse(store.failed)
            let alexis = try XCTUnwrap(store.profiles.first)
            let sam = try XCTUnwrap(store.active)
            XCTAssertEqual([alexis.name, alexis.defaultName, sam.name], ["Alexis", "Alex", "Sam"])
            XCTAssertEqual(sam.avatar, 3)
            XCTAssertEqual(sam.portrait, Data([1, 2, 3, 255, 254]))
            XCTAssertEqual([sam.look.wallpaper, sam.gamepadLayout], ["Custom/One", "arcane"])
            XCTAssertEqual(sam.createdAt, Date(timeIntervalSinceReferenceDate: 780_000_001))
            XCTAssertEqual(sam.spotlightPlatform, .steam)
            XCTAssertEqual(sam.favorites.count, 1)
            XCTAssertTrue(sam.sharesPresence && !sam.sharesCurrentGame && sam.matchesPIN("0427"))
            XCTAssertNil(alexis.knownControllers)
            XCTAssertEqual(store.profiles(knowing: pad("hid:one")), [])
            XCTAssertEqual(try Data(contentsOf: file), Data(profilesFrom064.utf8))

            XCTAssertTrue(store.rememberController(pad("hid:one"), for: alexis.id))
            let after = try SavedProfiles(url)
            XCTAssertEqual([after.originalID, after.activeID], [before.originalID, before.activeID])
            XCTAssertEqual(after.profiles.last, before.profiles.last)
            var first = try XCTUnwrap(after.profiles.first)
            XCTAssertNotNil(first.removeValue(forKey: "knownControllers"))
            XCTAssertEqual(first, before.profiles.first)
        }
    }

    func testLockedProfileIsNeverRewrittenWithoutItsPIN() throws {
        try withDirectory { url in
            let file = url.appendingPathComponent("profiles.json")
            try Data(profilesFrom064.utf8).write(to: file)
            let store = LocalProfileStore(directory: url, settings: .init(), name: "Unused")
            let alexis = try XCTUnwrap(store.profiles.first)
            let sam = try XCTUnwrap(store.active)
            // Being the last profile used is no proof: the startup picker may still be waiting for the PIN.
            XCTAssertFalse(store.rememberController(pad("hid:one"), for: sam.id))
            XCTAssertFalse(store.rememberController(pad("hid:one"), for: sam.id, unlockedProfileIDs: [alexis.id]))
            XCTAssertEqual(try Data(contentsOf: file), Data(profilesFrom064.utf8))
            XCTAssertFalse(store.failed)

            XCTAssertTrue(store.rememberController(pad("hid:one"), for: sam.id, unlockedProfileIDs: [sam.id]))
            let locked = try XCTUnwrap(SavedProfiles(url).profiles.last)
            // Someone else picks the same controller: the locked profile keeps its own, and the player is asked again.
            XCTAssertTrue(store.rememberController(pad("hid:one"), for: alexis.id))
            XCTAssertEqual(try SavedProfiles(url).profiles.last, locked)
            XCTAssertEqual(store.profiles(knowing: pad("hid:one")).map(\.id), [alexis.id, sam.id])
            XCTAssertTrue(store.rememberController(pad("hid:one"), for: alexis.id, unlockedProfileIDs: [sam.id]))
            XCTAssertEqual(store.profiles(knowing: pad("hid:one")).map(\.id), [alexis.id])
        }
    }

    func testControllerFollowsItsLastProfileAndSurvivesOtherEdits() throws {
        try withDirectory { url in
            let store = LocalProfileStore(directory: url, settings: .init(), name: "Alex")
            let alex = try XCTUnwrap(store.active)
            let jade = LocalProfile(name: "Jade", look: alex.look)
            XCTAssertTrue(store.update(jade))
            XCTAssertTrue(store.rememberController(pad("hid:one"), for: alex.id))
            XCTAssertTrue(store.rememberController(pad("hid:two"), for: alex.id))
            // Jade has no PIN and chose nothing: the field stays absent from the file, not empty.
            let unchosen = try XCTUnwrap(SavedProfiles(url).profiles.last)
            XCTAssertEqual(unchosen["name"], .string("Jade"))
            XCTAssertNil(unchosen["knownControllers"])
            let file = url.appendingPathComponent("profiles.json")
            let saved = try Data(contentsOf: file)
            XCTAssertTrue(store.rememberController(pad("hid:one"), for: alex.id))
            XCTAssertEqual(try Data(contentsOf: file), saved)

            XCTAssertTrue(store.rememberController(pad("hid:one"), for: jade.id))
            // A screen that read the profile earlier saves its own change.
            var stale = alex
            stale.avatar = 4
            XCTAssertTrue(store.update(stale))
            let reopened = LocalProfileStore(directory: url, settings: .init(), name: "Unused")
            XCTAssertEqual(reopened.active?.avatar, 4)
            XCTAssertEqual(reopened.profiles(knowing: pad("hid:one")).map(\.id), [jade.id])
            XCTAssertEqual(reopened.profiles(knowing: pad("hid:two")).map(\.id), [alex.id])
        }
    }

    func testGuestAndControllerWithoutIdentityAreNotRemembered() throws {
        try withDirectory { url in
            let store = LocalProfileStore(directory: url, settings: .init(), name: "Host")
            let host = try XCTUnwrap(store.active)
            let guest = LocalProfile(name: "Guest", look: host.look)
            let file = url.appendingPathComponent("profiles.json")
            let saved = try Data(contentsOf: file)
            XCTAssertTrue(store.beginGuest(guest))
            XCTAssertFalse(store.rememberController(pad("hid:one"), for: guest.id, unlockedProfileIDs: [guest.id]))
            // The model alone cannot tell two controllers apart.
            XCTAssertFalse(store.rememberController(pad(nil), for: host.id))
            XCTAssertFalse(store.rememberController(pad(""), for: host.id))
            XCTAssertEqual(store.profiles(knowing: pad(nil)), [])
            XCTAssertEqual(try Data(contentsOf: file), saved)
        }
    }

    private func withDirectory(_ body: (URL) throws -> Void) throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: url) }
        try body(url)
    }

    func testMigrationCreatesOneProfileWithExistingLookAndRetainsLastChoice() throws {
        try withDirectory { url in
            var settings = AppSettings()
            settings.colorThemeID = "arcane-flow"
            settings.wallpaperID = "Custom/One"
            settings.settingsWallpaperID = "Custom/Two"
            settings.spotlightOrder = ["card:activity"]
            let store = LocalProfileStore(directory: url, settings: settings, name: "Local")
            let first = try XCTUnwrap(store.active)
            XCTAssertEqual(first.look, .init(settings))
            XCTAssertEqual(store.originalID, first.id)
            XCTAssertFalse(store.remove(first.id))
            XCTAssertNil(first.appearsOnline)
            var other = LocalProfile(name: "  Jade ", avatar: 2, look: .init(AppSettings()))
            other.appearsOnline = false
            XCTAssertTrue(store.update(other))
            XCTAssertEqual(store.active?.id, first.id)
            let profileFile = url.appendingPathComponent("profiles.json")
            let existing = try Data(contentsOf: profileFile)
            XCTAssertTrue(store.choose(other.id))
            XCTAssertEqual(try Data(contentsOf: profileFile), existing)
            XCTAssertEqual(LocalProfileStore(directory: url, settings: .init(), name: "Other").active?.id, other.id)
            let game = UUID()
            XCTAssertTrue(store.toggleFavorite(game))
            let reopened = LocalProfileStore(directory: url, settings: .init(), name: "Do not reimport")
            XCTAssertEqual(reopened.active?.name, "Jade")
            XCTAssertEqual(reopened.active?.favorites, [game])
            XCTAssertEqual(reopened.active?.appearsOnline, false)
            XCTAssertTrue(reopened.remove(other.id))
            XCTAssertEqual(reopened.active, first)
        }
    }

    func testCorruptProfileFileIsNotReplaced() throws {
        try withDirectory { url in
            let file = url.appendingPathComponent("profiles.json")
            let original = Data("{not JSON".utf8)
            try original.write(to: file)
            let store = LocalProfileStore(directory: url, settings: .init(), name: "Local")
            XCTAssertTrue(store.failed)
            XCTAssertNil(store.active)
            XCTAssertFalse(store.update(LocalProfile(name: "Other", look: .init(.init()))))
            XCTAssertEqual(try Data(contentsOf: file), original)
        }
    }

    func testOriginalProfileCannotBeRemovedWhileAnotherIsActive() throws {
        try withDirectory { url in
            let store = LocalProfileStore(directory: url, settings: .init(), name: "Original")
            let original = try XCTUnwrap(store.active)
            let other = LocalProfile(name: "Jade", look: .init(AppSettings()))
            XCTAssertTrue(store.update(other))
            XCTAssertTrue(store.choose(other.id))
            XCTAssertFalse(store.remove(original.id))
            let reopened = LocalProfileStore(directory: url, settings: .init(), name: "Unused")
            XCTAssertTrue(reopened.profiles.contains(original))
            XCTAssertEqual(reopened.active?.id, other.id)
        }
    }

    func testStartupPreferenceMigratesAndPersists() throws {
        let decoder = JSONDecoder()
        for (json, expected): (String, ProfileStartup) in [
            ("{}", .ask), (#"{"showProfilePicker":true}"#, .ask), (#"{"showProfilePicker":false}"#, .last)
        ] {
            XCTAssertEqual(try decoder.decode(AppSettings.self, from: Data(json.utf8)).profileStartup, expected)
        }
        let settings = AppSettings(profileStartup: .profile(UUID()))
        let encoded = try JSONEncoder().encode(settings)
        XCTAssertEqual(try decoder.decode(AppSettings.self, from: encoded).profileStartup, settings.profileStartup)
    }

    func testStartupUsesPinnedProfileOrAsksWhenItIsDeleted() throws {
        try withDirectory { url in
            let settings = AppSettings()
            let store = LocalProfileStore(directory: url, settings: settings, name: "Alex")
            let alex = try XCTUnwrap(store.active)
            let sam = LocalProfile(name: "Sam", look: .init(settings))
            XCTAssertTrue(store.update(sam))
            XCTAssertFalse(store.needsStartupPicker(.profile(sam.id)))
            XCTAssertEqual(store.active?.id, sam.id)
            XCTAssertTrue(store.choose(alex.id))
            let reopened = LocalProfileStore(directory: url, settings: settings, name: "Unused")
            XCTAssertFalse(reopened.needsStartupPicker(.last))
            XCTAssertEqual(reopened.active?.id, alex.id)
            XCTAssertFalse(reopened.needsStartupPicker(.profile(sam.id)))
            XCTAssertEqual(reopened.active?.id, sam.id)
            XCTAssertTrue(reopened.remove(sam.id))
            XCTAssertTrue(reopened.needsStartupPicker(.profile(sam.id)))
            XCTAssertEqual(ProfileStartup.profile(sam.id).available(in: reopened.profiles), .ask)
            XCTAssertEqual(reopened.active?.id, alex.id)
        }
    }

    func testBackupIsCreatedOnceAndCanRestoreLegacyFiles() throws {
        try withDirectory { url in
            let settingsURL = url.appendingPathComponent("settings.json")
            let original = try JSONEncoder().encode(AppSettings())
            try original.write(to: settingsURL)
            let store = LocalProfileStore(directory: url, settings: .init(), name: "Original")
            XCTAssertNotNil(store.active)
            let backup = url.appendingPathComponent("profiles-migration-backup/settings.json")
            XCTAssertEqual(try Data(contentsOf: backup), original)
            let after = Data("new settings".utf8)
            try after.write(to: settingsURL)
            let again = LocalProfileStore(directory: url, settings: .init(), name: "Do not reimport")
            XCTAssertEqual(again.active, store.active)
            XCTAssertEqual(try Data(contentsOf: backup), original)
            try Data(contentsOf: backup).write(to: settingsURL, options: .atomic)
            XCTAssertEqual(try Data(contentsOf: settingsURL), original)
        }
    }

    func testAQuickProfileDrawsAPortraitThatIsNotTheGuests() {
        let look = LocalProfile.Look(AppSettings())
        let drawn = Set((0..<400).map { _ in LocalProfile.quick(look: look).avatar })
        XCTAssertGreaterThan(drawn.count, 1)
        XCTAssertTrue(drawn.allSatisfy { (0..<LocalProfile.avatarCount - 1).contains($0) })
        XCTAssertEqual(LocalProfile.quick(look: look).name, "")
    }

    func testHistoryMigratesWithoutChangingLegacyAndKeepsLaunchOwner() throws {
        try withDirectory { url in
            let file = url.appendingPathComponent("play-sessions.json")
            let game = UUID(), second = UUID(), profile = UUID()
            var now = Date(timeIntervalSinceReferenceDate: 900)
            let legacy = PlaySession(gameID: game, titleID: "old", bundleID: nil, startedAt: now,
                                     endedAt: now + 70, lastHeartbeatAt: now + 70)
            let data = try JSONEncoder().encode([legacy])
            try data.write(to: file)
            now += 70
            let store = PlaySessionStore(fileURL: file, now: { now })
            XCTAssertEqual(try Data(contentsOf: file), data)
            XCTAssertEqual(store.totalDuration(for: game), 70)
            store.expectStart(gameID: second)
            store.profileID = profile
            XCTAssertNil(store.lastPlayed(for: game))
            XCTAssertTrue(store.start(gameID: second, sourceID: "launch"))
            now += 40
            XCTAssertTrue(store.end(gameID: second).isEmpty)
            XCTAssertEqual(store.totalDuration(for: second), 0)
            XCTAssertTrue(store.start(gameID: game, sourceID: "scoped"))
            now += 20
            XCTAssertEqual(store.end(gameID: game).first?.profileID, profile)
            let reopened = PlaySessionStore(fileURL: file)
            XCTAssertEqual(reopened.totalDuration(for: second), 40)
            XCTAssertEqual(reopened.totalDuration(for: game), 70)
            reopened.profileID = profile
            XCTAssertEqual(reopened.totalDuration(for: game), 20)
            XCTAssertEqual(try Data(contentsOf: file), data)
        }
    }

    // A refused start must not assign the next player's session to the previous profile.
    func testAbandonedStartDoesNotAssignTheNextSessionToTheOldProfile() throws {
        try withDirectory { url in
            let file = url.appendingPathComponent("play-sessions.json")
            let first = UUID(), second = UUID(), game = UUID()
            var now = Date(timeIntervalSinceReferenceDate: 900)
            let store = PlaySessionStore(fileURL: file, now: { now })
            store.profileID = first
            store.expectStart(gameID: game)
            store.abandonStart(gameID: game)
            store.profileID = second
            XCTAssertTrue(store.start(gameID: game, sourceID: "fixture"))
            now += 45
            store.end(gameID: game)

            let reopened = PlaySessionStore(fileURL: file, now: { now })
            XCTAssertNil(reopened.loadError)
            reopened.profileID = first
            XCTAssertEqual(reopened.totalDuration(for: game), 0)
            reopened.profileID = second
            XCTAssertEqual(reopened.totalDuration(for: game), 45)
        }
    }
}
