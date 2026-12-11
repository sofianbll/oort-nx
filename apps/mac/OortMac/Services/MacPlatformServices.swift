import OortLibrary

/// Every Mac implementation of the core's joints, given in one place: by the app before anything else
/// (`NXLibraryApp.init`), and by every probe that runs the core (`Tests/CatalogAppChecks/ProbeStart.swift`).
enum MacPlatformServices {
    /// The command that prints rclone's configuration password, one place for rclone (`register`) and for the Permissions
    /// page, which runs it to check the read (`MacKeychainSecretStore.readPassword`). The account and service are
    /// written here, not read from `RcloneConfiguration` (package access): probes compile this file outside the package.
    /// `PermissionsModelTests` holds them equal to `RcloneConfiguration.account` and `.service`.
    static var rclonePasswordArguments: [String] {
        ["/usr/bin/security", "find-generic-password", "-a", "rclone", "-s", "rclone-config", "-w"]
    }

    static func register() {
        PlatformServices.register(imageResizer: ImageIOResizer(), languageDetector: NaturalLanguageDetector(),
                                  rclonePasswordCommand: rclonePasswordArguments.joined(separator: " "))
    }
}
