// swift-tools-version: 6.0
import PackageDescription

// The names and folders below come from architecture/names.json; change them there and run scripts/generate.
// BEGIN GENERATED NAMES (architecture/names.json, scripts/generate_names.py)
let packageName = "OortNX"
let cSystem = (name: "CSystem", path: "core/CSystem")
let core = (name: "OortCore", path: "core/OortCore")
let library = (name: "OortLibrary", path: "core/OortLibrary")
let commandDrainFixture = (name: "CommandDrainFixture", path: "core/Tests/CommandDrainFixture")
let nxnative = (name: "NxnativeAdapter", path: "engines/nxnative/NxnativeAdapter")
let mac = (name: "OortMac", path: "apps/mac/OortMac")
let companion = (name: "OortCompanion", path: "apps/pc/companion")
let pcCommand = (name: "OortPCCommand", path: "apps/pc/cli", product: "oort-core")
let coreTests = (name: "OortCoreTests", path: "core/Tests/OortCoreTests")
let libraryTests = (name: "OortLibraryTests", path: "core/Tests/OortLibraryTests")
let nxnativeTests = (name: "NxnativeAdapterTests", path: "engines/nxnative/Tests/NxnativeAdapterTests")
let macTests = (name: "OortMacTests", path: "apps/mac/Tests/OortMacTests")
let companionTests = (name: "OortCompanionTests", path: "apps/pc/tests/companion")
// END GENERATED NAMES

// Linux builds and tests the core from this manifest (R3). The Mac's targets are declared on a Mac only.
let coreTargets: [Target] = [
    .target(name: cSystem.name, path: cSystem.path),
    .target(name: core.name, path: core.path, swiftSettings: [.swiftLanguageMode(.v6)]),
    .target(name: library.name,
            dependencies: [.byName(name: core.name), .byName(name: cSystem.name, condition: .when(platforms: [.linux])),
                           .product(name: "Crypto", package: "swift-crypto")],
            path: library.path,
            // The string catalogue is copied as written (L10n.Catalog reads it): SwiftPM compiles one only on Apple
            // systems. The exclusion only takes it out of the processed folder.
            exclude: ["Resources/Localizable.xcstrings"],
            resources: [.copy("Resources/Localizable.xcstrings"), .process("Resources")],
            swiftSettings: [.swiftLanguageMode(.v6)]),
    // The reviewed screens and reference tree are read by IntegrationScreenTests from their source paths.
    .testTarget(name: libraryTests.name, dependencies: [.byName(name: library.name)], path: libraryTests.path,
                exclude: ["Screens"]),
    .testTarget(name: coreTests.name, dependencies: [.byName(name: core.name)], path: coreTests.path),
    // Built alongside the test bundles; no app or library product depends on the fixture.
    .executableTarget(name: commandDrainFixture.name, path: commandDrainFixture.path),
]

let pcTargets: [Target] = [
    .target(name: companion.name,
            dependencies: [.byName(name: core.name), .byName(name: library.name),
                           .product(name: "Crypto", package: "swift-crypto")],
            path: companion.path, swiftSettings: [.swiftLanguageMode(.v6)]),
    .executableTarget(name: pcCommand.name, dependencies: [.byName(name: companion.name)],
                      path: pcCommand.path, swiftSettings: [.swiftLanguageMode(.v6)]),
    .testTarget(name: companionTests.name, dependencies: [.byName(name: companion.name), .byName(name: library.name)],
                path: companionTests.path, swiftSettings: [.swiftLanguageMode(.v6)]),
]

#if os(macOS)
let macProducts: [Product] = [
    .library(name: nxnative.name, targets: [nxnative.name]),
    .executable(name: mac.name, targets: [mac.name]),
]
let macTargets: [Target] = [
    .target(name: nxnative.name, dependencies: [.byName(name: library.name)], path: nxnative.path,
            swiftSettings: [.swiftLanguageMode(.v6)]),
    .executableTarget(
        name: mac.name,
        dependencies: [.byName(name: library.name), .byName(name: nxnative.name)],
        path: mac.path
    ),
    .testTarget(
        name: nxnativeTests.name,
        dependencies: [.byName(name: library.name), .byName(name: nxnative.name)],
        path: nxnativeTests.path
    ),
    // What only the Mac does (its Trash, FSEvents, the network monitor, the update of the app, SwiftUI motion).
    .testTarget(name: macTests.name, dependencies: [.byName(name: mac.name)], path: macTests.path),
]
#else
let macProducts: [Product] = []
let macTargets: [Target] = []
#endif

let package = Package(
    name: packageName,
    defaultLocalization: "en",
    // iOS and Mac Catalyst: the iPhone and iPad app (mobile/Package.swift) builds the portable core and nothing else here.
    platforms: [.macOS("26.0"), .iOS("26.0"), .macCatalyst("26.0")],
    products: [.library(name: core.name, targets: [core.name]),
               .library(name: library.name, targets: [library.name]),
               .executable(name: pcCommand.product, targets: [pcCommand.name])] + macProducts,
    // On Apple systems Crypto is CryptoKit; elsewhere it is the same API on BoringSSL.
    dependencies: [.package(url: "https://github.com/apple/swift-crypto.git", exact: "5.4.0")],
    targets: coreTargets + pcTargets + macTargets,
    swiftLanguageModes: [.v5]
)
