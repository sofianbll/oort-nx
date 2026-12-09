import Foundation
import OortLibrary
import Security

/// The login keychain keeps rclone's configuration password (`SecretStore`): the code the core ran before, unchanged.
/// rclone reads it back with the password command supplied by `MacPlatformServices`.
struct MacKeychainSecretStore: SecretStore {
    struct KeychainFailure: Error {}

    public func ensureSecret(service: String, account: String) throws {
        // The CLI password command reads the file-based login keychain, not the Data Protection keychain.
        var login: SecKeychain?
        let path = NSHomeDirectory() + "/Library/Keychains/login.keychain-db"
        guard SecKeychainOpen(path, &login) == errSecSuccess, let login else { throw KeychainFailure() }
        try Self.ensureSecret(service: service, account: account, in: login)
    }

    static func ensureSecret(service: String, account: String, in login: SecKeychain) throws {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account
        ]
        var search = query
        search[kSecMatchSearchList] = [login]
        let found = SecItemCopyMatching(search as CFDictionary, nil)
        if found == errSecSuccess { return }
        guard found == errSecItemNotFound else { throw KeychainFailure() }

        var bytes = Data(count: 32)
        guard bytes.withUnsafeMutableBytes({ SecRandomCopyBytes(kSecRandomDefault, 32, $0.baseAddress!) }) == errSecSuccess
        else { throw KeychainFailure() }
        var item = query
        item[kSecUseKeychain] = login
        item[kSecValueData] = bytes.base64EncodedData()
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess || status == errSecDuplicateItem else { throw KeychainFailure() }
    }
}

extension MacKeychainSecretStore {
    /// Whether the login keychain hands out the connection password to `/usr/bin/security`, the command rclone runs
    /// (`MacPlatformServices`). Only the exit status is kept: the value goes to the null device, never into the app.
    /// A password that cannot be read leaves the connection locked; this is the read that tells.
    static func canReadPassword(service: String, account: String) async -> Bool {
        await Task.detached(priority: .utility) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
            process.arguments = ["find-generic-password", "-a", account, "-s", service, "-w"]
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            do { try process.run() } catch { return false }
            process.waitUntilExit()
            return process.terminationStatus == 0
        }.value
    }
}
