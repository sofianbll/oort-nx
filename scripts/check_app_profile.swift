// Run as a headless executable inside a temporary app with the built app's Info.plist.
// Reading the actual defaults accessor catches startup failures hidden by unmarked unit-test hosts.
// This probe never runs the importer or writes preferences or launcher data.
import Foundation
import OortLibrary

try AppData.validateBuildIdentity(Bundle.main.infoDictionary ?? [:])
let defaults = AppData.preferences
precondition(defaults === UserDefaults.standard, "The distinct bundle ID must select the app's own preferences")
// A release copy may carry either release identifier; a development copy only its own.
// `preferencesDomain` still names the current one: it changes with the packaged bundle identifier.
let identifiers = AppData.profile.isDevelopment ? [AppData.profile.preferencesDomain] : AppDataProfile.releaseIdentifiers
precondition(identifiers.contains(Bundle.main.bundleIdentifier ?? ""), "Preferences must belong to this profile")
let folder = AppData.profile.isTrial2 ? "Oort NX Dev Trial2" :
    AppData.profile.isDevelopment ? "Oort NX Dev" : "Oort NX"
precondition(AppData.supportRoot.lastPathComponent == folder)
precondition(AppData.cacheRoot.lastPathComponent == folder)
print("Packaged profile identity, preferences and roots verified without UI or data writes.")
