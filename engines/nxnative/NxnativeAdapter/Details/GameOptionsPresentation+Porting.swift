import Foundation
import OortLibrary

extension GameOptionsBuildSettings {
    /// What a ported build's saved settings decide about the rows.
    public init(_ snapshot: GameSettingsSnapshot) {
        var choiceNotes: [String: String] = [:]
        for key in GameOptionsRow.settingRows.filter(\.isChoice).compactMap(\.settingKey) {
            guard let setting = snapshot.setting(key), setting.optionNotes != nil,
                  let note = setting.note(for: snapshot.value(key) ?? setting.defaultValue ?? ""), !note.isEmpty else { continue }
            choiceNotes[key] = note
        }
        self.init(fixed: snapshot.fixed,
                  visible: Set(GameOptionsRow.settingRows.compactMap(\.settingKey).filter(snapshot.visible))
                    .union(snapshot.multiplayerModes.isEmpty ? [] : [NextendoLaunch.networkKey]),
                  offersRenderScale: snapshot.isOffered("DM_RENDER_SCALE"),
                  hasMoreSettings: !snapshot.extraSettings.isEmpty, choiceNotes: choiceNotes)
    }
}

extension GameOptionsPresentation {
    /// A ported game's options, with its build's settings (nil for a build without saved choices).
    public init(supportsRenderScale: Bool, isPlayable: Bool, sourcesDetached: Bool,
                toolchainBlocked: Bool = false, toolchainHint: String? = nil, hasStorePage: Bool = false,
                offersStoreSearch: Bool = false,
                gameName: String = "",
                removalPlan: GameRemovalPlan = .init(app: false, buildCache: false), revealsGameFiles: Bool = false,
                cheatsValue: String = "None", modsValue: String = "None", settings: GameSettingsSnapshot?,
                onlineRiskMods: Bool = false, codeModsOff: Bool = false, supportsGameDisplay: Bool = false, appMissing: Bool = false,
                 hasBuildLog: Bool = true, cloudRebuild: CloudRebuild = .none, cloudOnlyRemoval: Bool = false) {
        self.init(supportsRenderScale: supportsRenderScale, isPlayable: isPlayable, sourcesDetached: sourcesDetached,
                  toolchainBlocked: toolchainBlocked, toolchainHint: toolchainHint, hasStorePage: hasStorePage,
                  offersStoreSearch: offersStoreSearch, gameName: gameName, removalPlan: removalPlan,
                  revealsGameFiles: revealsGameFiles, cheatsValue: cheatsValue, modsValue: modsValue,
                  buildSettings: settings.map(GameOptionsBuildSettings.init), onlineRiskMods: onlineRiskMods,
                  codeModsOff: codeModsOff,
                  supportsGameDisplay: supportsGameDisplay, appMissing: appMissing, hasBuildLog: hasBuildLog,
                   cloudRebuild: cloudRebuild, cloudOnlyRemoval: cloudOnlyRemoval)
    }
}
