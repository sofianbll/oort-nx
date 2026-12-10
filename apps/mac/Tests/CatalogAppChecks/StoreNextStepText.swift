import Foundation

@MainActor
func checkNextStepText(_ output: URL) throws {
    let cases: [(String, [String], [String])] = [
        ("online-app", ["app dans ton cloud", "telecharger l'app", "temps de jeu", "derniere partie", "plateforme", "aucune description"], []),
        ("offline-local", ["app sur ce mac", "jouer"], ["telecharger"]),
        ("offline-app", ["dernier emplacement connu", "app dans ton cloud"], []),
        ("reference-files", ["bibliotheque suivie", "telecharger les fichiers du jeu", "compile apres le telechargement"], []),
        ("local-files", ["fichiers du jeu sur ce mac", "compiler"], []),
        // Build stays pressable: it opens Settings → Engine. The PDF splits the line's last word from the rest.
        ("engine-blocked", ["verifie le moteur avant de", "compiler"], []),
        // E07: the cause and when to refresh, not "Cloud unavailable".
        ("offline-cache", ["hors ligne : google drive est injoignable", "actualise une fois de nouveau en ligne"],
         ["cloud indisponible", "telecharger", "jouer", "localise"]),
        ("cache-only", ["associer les sources", "associe ses sources"], ["telecharger", "jouer", "localise"]),
        ("unchecked", ["cloud non verifie"], ["telecharger", "localise"]),
        ("running", ["telechargement de l'app", "42"], ["telecharger"]),
        ("verifying", ["verification de l'app"], ["telecharger"]),
        ("waiting", ["en attente de la fermeture du jeu"], ["telecharger"]),
        ("queued", ["en attente"], ["telecharger"]),
        ("refreshing", ["verification"], ["telecharger"]),
        ("blocked", ["telechargement indisponible"], ["telecharger"]),
        // A missing app with its game files here builds again; Unavailable only when nothing can play.
        ("app-missing-files", ["app introuvable", "fichiers du jeu", "compiler"], ["indisponible", "compile depuis"]),
        ("app-missing-cloud", ["app dans ton cloud", "telecharger l'app"], ["indisponible"]),
        ("app-missing-nothing", ["associer les sources", "app et fichiers du jeu introuvables"], ["indisponible", "telecharger"]),
        ("app-missing-failed", ["echec de la compilation", "reessayer", "ouvrir le journal"], ["indisponible"]),
        ("spotlight-app-missing-files", ["app introuvable", "fichiers du jeu", "compiler"], ["indisponible"]),
        ("spotlight-app-missing-cloud", ["telecharger"], ["indisponible"]),
        ("spotlight-app-missing-nothing", ["app et fichiers du jeu introuvables", "associer les sources",
                                           "remets l'app dans son dossier"], ["indisponible"]),
        ("spotlight-app-missing-failed", ["echec de la compilation", "reessayer"], ["indisponible"]),
        ("collection-app-missing-files", ["app introuvable", "fichiers du jeu"], ["indisponible"]),
        ("collection-app-missing-nothing", ["app et fichiers du jeu introuvables", "remets l'app dans son dossier"], []),
        ("collection-app-missing-failed", ["echec de la compilation"], ["pas encore compile"]),
        // A failure says what to do and the second pill does it; the log stays one press away only when no button fixes it.
        ("failed-keys", ["echec de la compilation", "importe prod.keys depuis la console", "reessayer", "importer prod.keys"],
         ["ouvrir le journal"]),
        ("failed-refused", ["echec de la compilation", "espace disque insuffisant", "libere de l'espace", "reessayer",
                            "ouvrir stockage"], ["ouvrir le journal"]),
        ("spotlight-failed-keys", ["echec de la compilation", "importe prod.keys depuis la console", "importer prod.keys"],
         ["ouvrir le journal"]),
        ("spotlight-failed-refused", ["espace disque insuffisant", "ouvrir stockage"], ["ouvrir le journal"]),
        ("collection-failed-keys", ["echec de la compilation"], ["pas encore compile"]),
    ]
    for (state, expected, unexpected) in cases {
        let screen = try readProbeText(output, name: state + "-1120")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "fr"))
            .replacingOccurrences(of: "’", with: "'")
        let missing = expected.filter { !screen.contains($0) }
        let found = unexpected.filter { screen.contains($0) }
        let hidden = assertVisible(output, name: state + "-1120", expected)
        guard missing.isEmpty && found.isEmpty && hidden.isEmpty else {
            FileHandle.standardError.write(Data("\(state): missing \(missing); unexpected \(found); not visible \(hidden)\n\(screen)\n".utf8))
            exit(1)
        }
    }
}
