import Foundation
import Security
import XCTest
@testable import OortMac

final class MacKeychainSecretStoreTests: XCTestCase {
    func testCreatesAMissingSecretButDoesNotReplaceAnExistingOne() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent("oort-keychain-\(UUID())")
        try files.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: root) }
        let path = root.appendingPathComponent("fixture.keychain").path
        let passphrase = Data("synthetic test keychain only".utf8)
        var interaction = DarwinBoolean(true)
        guard SecKeychainGetUserInteractionAllowed(&interaction) == errSecSuccess else {
            return XCTFail("Cannot read the prompt policy")
        }
        guard SecKeychainSetUserInteractionAllowed(false) == errSecSuccess else {
            return XCTFail("Cannot disable prompts for the fixture keychain")
        }
        defer { _ = SecKeychainSetUserInteractionAllowed(interaction.boolValue) }
        var created: SecKeychain?
        let result = passphrase.withUnsafeBytes {
            SecKeychainCreate(path, UInt32($0.count), $0.baseAddress, false, nil, &created)
        }
        XCTAssertEqual(result, errSecSuccess)
        let keychain = try XCTUnwrap(created)
        defer { XCTAssertEqual(SecKeychainDelete(keychain), errSecSuccess) }
        let service = "oort-fixture-\(UUID())"
        func query(_ account: String) -> [CFString: Any] {
            [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
        }
        func read(_ account: String) throws -> Data {
            var search = query(account)
            search[kSecMatchSearchList] = [keychain]
            search[kSecReturnData] = true
            var value: CFTypeRef?
            XCTAssertEqual(SecItemCopyMatching(search as CFDictionary, &value), errSecSuccess)
            return try XCTUnwrap(value as? Data)
        }
        let original = Data("original synthetic entry".utf8)
        var entry = query("existing")
        entry[kSecUseKeychain] = keychain
        entry[kSecValueData] = original
        XCTAssertEqual(SecItemAdd(entry as CFDictionary, nil), errSecSuccess)
        try MacKeychainSecretStore.ensureSecret(service: service, account: "existing", in: keychain)
        XCTAssertTrue(try read("existing") == original, "The existing fixture entry changed")

        try MacKeychainSecretStore.ensureSecret(service: service, account: "new", in: keychain)
        let generated = try read("new")
        XCTAssertEqual(Data(base64Encoded: generated)?.count, 32)
        try MacKeychainSecretStore.ensureSecret(service: service, account: "new", in: keychain)
        XCTAssertTrue(try read("new") == generated, "A second ensure must keep the first value")
    }
}
