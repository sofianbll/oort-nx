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
    /// What `security` exits with when the item does not exist: `errSecItemNotFound` is -25300 (Apple, Security
    /// framework result codes), and the tool reports a status as its low byte, 44 (seen on macOS 27 with an unknown
    /// service). `man security` does not list the codes.
    static let itemNotFoundStatus: Int32 = 44

    /// Reads the connection password the way rclone does, and keeps only the exit status: the value goes to the null
    /// device, never into the app. The wait runs on its own queue, not in the cooperative pool: a locked keychain waits
    /// for the player. Cancelling the task ends the command.
    static func readPassword() async -> PasswordRead {
        let command = MacPlatformServices.rclonePasswordArguments
        let process = Process()
        process.executableURL = URL(fileURLWithPath: command[0])
        process.arguments = Array(command.dropFirst())
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    do { try process.run() } catch { return continuation.resume(returning: .refused) }
                    process.waitUntilExit()
                    switch process.terminationStatus {
                    case 0: continuation.resume(returning: .read)
                    case itemNotFoundStatus: continuation.resume(returning: .absent)
                    default: continuation.resume(returning: .refused)
                    }
                }
            }
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }
}
