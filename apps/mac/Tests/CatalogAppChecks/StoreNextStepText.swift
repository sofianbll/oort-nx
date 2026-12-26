import Foundation

@MainActor
func checkNextStepText(_ output: URL) throws {
    let cases: [(String, [String], [String])] = [
        ("online-app", ["app dans ton cloud", "telecharger l'app", "temps de jeu", "pas encore joue", "plateforme", "aucune description"], []),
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
        // The end of a download is not "Ready": the build, running or waiting, is the game's one state.
        ("spotlight-porting-after-download", ["compilation"], ["pret", "jouable", "pas encore compile"]),
        ("porting-after-download", ["compilation"], ["pret", "jouable"]),
        // The queue's pill is focused here, so it offers Cancel.
        ("spotlight-queued-after-download", ["annuler"], ["pret", "jouable"]),
        ("spotlight-to-build-after-download", ["compiler", "pas encore compile"], ["pret"]),
        // A mod stopped the build: its name, why, and the button that gets past it, whether an earlier app plays or not.
        ("failed-mod", ["echec de la compilation", "lune sans musique est fait pour une autre version du jeu",
                        "desactiver ce mod et recompiler", "ouvrir le journal"], ["compilation s'est arretee"]),
        ("failed-mod-playable", ["jouer", "lune sans musique est fait pour une autre version du jeu",
                                 "desactiver ce mod et recompiler", "ouvrir le journal"], ["compilation s'est arretee"]),
        ("spotlight-failed-mod", ["lune sans musique est fait pour une autre version du jeu",
                                  "desactiver ce mod et recompiler"], ["compilation s'est arretee"]),
        ("spotlight-failed-mod-playable", ["jouer", "lune sans musique est fait pour une autre version du jeu",
                                           "desactiver ce mod et recompiler", "ouvrir le journal"],
         ["compilation s'est arretee", "jouable sur ce mac"]),
        ("collection-failed-mod", ["lune sans musique est fait pour une autre version du jeu"], ["compilation s'est arretee"]),
        // A rebuild waits its turn: neither the earlier app nor the last failure is the game's state.
        ("spotlight-queued-playable-after-download", ["annuler"], ["pret", "jouable"]),
        ("queued-playable-after-download", ["annuler"], ["pret", "jouable", "app sur ce mac"]),
        ("collection-porting-after-download", ["compilation en cours"], ["pas encore compile"]),
        ("collection-queued-after-download", ["en attente"], ["pas encore compile"]),
        ("collection-queued-failed", ["en attente"], ["echec de la compilation", "autre version du jeu"]),
        ("spotlight-queued-failed", ["annuler"], ["echec de la compilation", "autre version du jeu"]),
        // An earlier upload that failed does not speak over the build.
        ("porting-cloud-failed", ["compilation"], ["ancien envoi interrompu"]),
        ("spotlight-porting-cloud-failed", ["compilation"], ["ancien envoi interrompu"]),
        // The reason and the button say it all: no version of the mod is promised, and the earlier app is not talked about.
        ("failed-mod-playable", [], ["la version de ce mod", "app sur ce mac"]),
        ("spotlight-failed-mod-playable", [], ["la version de ce mod"]),
        ("failed-keys-playable", ["jouer", "ces cles ne permettent pas de dechiffrer le jeu", "ouvrir le journal", "importer prod.keys",
                                  "importe prod.keys depuis la console"], []),
        ("spotlight-failed-keys-playable", ["jouer", "ces cles ne permettent pas de dechiffrer le jeu", "ouvrir le journal", "importer prod.keys",
                                            "importe prod.keys depuis la console"], ["jouable"]),
        // A mod that is not known for sure is named as far as it is, and no button turns one off.
        ("failed-mod-unsure-playable", ["lune sans musique dans t… est fait pour une autre version du jeu",
                                        "desactive-le dans options → mods, puis recompile"], ["desactiver ce mod"]),
        ("spotlight-failed-mod-unsure-playable", ["lune sans musique dans t… est fait pour une autre version du jeu",
                                                  "desactive-le dans options → mods, puis recompile"], ["desactiver ce mod"]),
        ("failed-two-mods", ["les mods lune sans musique et lune rapide ne peuvent pas aller ensemble",
                             "desactive l'un des deux dans options → mods, puis recompile", "ouvrir le journal"], ["desactiver ce mod"]),
        ("spotlight-failed-two-mods", ["les mods lune sans musique et lune rapide ne peuvent pas aller ensemble",
                                       "desactive l'un des deux dans options → mods, puis recompile"], ["desactiver ce mod"]),
        // The longest button, beside Play, Options, Cloud and Favorite.
        ("failed-mod-playable-de", ["spielen", "optionen", "mod deaktivieren und neu kompilieren"], []),
        ("spotlight-failed-mod-playable-de", ["spielen", "optionen", "mod deaktivieren und neu kompilieren"], []),
    ]
    var problems = 0
    for (state, expected, unexpected) in cases {
        // Both readings, one per line: a text is found, and an unwanted one refused, in either.
        let screen = try [false, true].map { try readProbeText(output, name: state + "-1120", byLine: $0) }
            .joined(separator: "\n")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "fr"))
            .replacingOccurrences(of: "’", with: "'")
        let missing = expected.filter { !screen.contains($0) }
        let found = unexpected.filter { screen.contains($0) }
        let hidden = assertVisible(output, name: state + "-1120", expected)
        guard missing.isEmpty && found.isEmpty && hidden.isEmpty else {
            FileHandle.standardError.write(Data("\(state): missing \(missing); unexpected \(found); not visible \(hidden)\n\(screen)\n".utf8))
            problems += 1
            continue
        }
    }
    if problems > 0 { exit(1) }
}
