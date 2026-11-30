// On macOS: swift measure-integration-screens.swift <Mac> <WebView2 pictures> <WebKitGTK> [max error in px]
// Compare the tops of rendered glyphs, not DOM boxes. Settings is reported separately: its shell and rows are native.
import Foundation
import ImageIO
import Vision

let page = ["Intégrations", "Sources", "jouer via Steam", "Programmes", "Moteurs", "Services", "en ligne"]
let screens: [(String, [String])] = [
    ("list", page),
    ("settings", ["Intégrations", "Toutes les intégrations"]),
    ("activity", page),
    ("steam", ["Steam", "Trouve les jeux installés", "Relier", "Relié à Steam", "Vérifier", "3 jeux",
               "Les listes de jeux", "Continuer", "Ouvrir les jeux Steam"]),
    ("steam-off", ["Steam", "Trouve les jeux installés", "Relier", "Active Steam", "Vérifier", "3 jeux",
                   "Les listes de jeux", "Continuer", "Relie d’abord"]),
    ("steam-missing", ["Steam", "Trouve les jeux installés", "Relier", "Vérifier", "Introuvable",
                       "Les listes de jeux", "Continuer", "Relie d’abord"]),
    ("programs", ["Programmes", "N’importe quel", "Relier", "Ouvrir les", "Vérifier",
                  "Aucun programme ajouté", "Nom, emplacement", "Continuer", "Relie d’abord"]),
    ("online-off", ["en ligne", "sur les jeux", "Relier", "Active-le", "Vérifier",
                    "2 jeux connus", "leur numéro Steam", "Supprimer ce qui", "Continuer", "Relie d’abord"]),
    ("online-on", ["en ligne", "sur les jeux", "Relier", "Relié au magasin", "Vérifier",
                   "2 jeux connus", "leur numéro Steam", "Supprimer ce qui", "Continuer", "Rien d’autre à faire"]),
    ("question", ["Supprimer ce qui a", "Les jaquettes et descriptions", "Annuler"]),
]
let palettes = ["oort", "catppuccin-latte"]
let args = Array(CommandLine.arguments.dropFirst())
guard (3...4).contains(args.count), args.count == 3 || Double(args[3]).map({ $0.isFinite && $0 >= 0 }) == true else {
    FileHandle.standardError.write(Data("Expected three capture directories and an optional pixel budget.\n".utf8))
    exit(2)
}

func positions(_ file: URL, labels: [String], screen: String) throws -> [Double] {
    guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
          (image.width == 1440 || image.width == 2880), image.height * 8 == image.width * 5 else {
        throw Failure("Expected a 1440×900 capture (1× or 2×): \(file.path)")
    }
    let request = VNRecognizeTextRequest()
    request.recognitionLanguages = ["fr-FR"]
    // Omit the footer (which can repeat an action) and the side rail in Settings.
    let region = switch screen {
    case "settings": CGRect(x: 0.23, y: 0.75, width: 0.76, height: 0.22)
    case "question": CGRect(x: 0.33, y: 0.35, width: 0.34, height: 0.31)
    default: CGRect(x: 0.14, y: 0.18, width: 0.65, height: 0.75)
    }
    request.regionOfInterest = region
    try VNImageRequestHandler(cgImage: image).perform([request])
    let lines = (request.results ?? []).sorted { $0.boundingBox.midY > $1.boundingBox.midY }
    var cursor = lines.startIndex
    return try labels.map { label in
        while cursor < lines.endIndex {
            let line = lines[cursor]
            cursor += 1
            for candidate in line.topCandidates(3) {
                let text = candidate.string.replacingOccurrences(of: "'", with: "’")
                if text.range(of: label, options: [.caseInsensitive, .diacriticInsensitive]) != nil {
                    // The Vision line box is reliable even when the phrase includes a typographic apostrophe.
                    return (1 - region.minY - line.boundingBox.maxY * region.height) * 900
                }
            }
        }
        throw Failure("\(file.path): missing landmark « \(label) » after the preceding landmark. OCR: \(lines.compactMap { $0.topCandidates(1).first?.string })")
    }
}

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

do {
    let roots = args.prefix(3).map { URL(fileURLWithPath: $0, isDirectory: true) }
    var worst = 0.0
    var failures = [String]()
    print("palette\tscreen\tlandmark\tMac y\tWindows y\tLinux y\tWindows − Mac\tLinux − Mac")
    for palette in palettes {
        for (screen, labels) in screens {
            do {
                let mac = try positions(roots[0].appendingPathComponent("\(palette)/\(screen).png"), labels: labels, screen: screen)
                let pc = try roots.dropFirst().map {
                    try positions($0.appendingPathComponent("integrations-\(palette)-\(screen).png"), labels: labels, screen: screen)
                }
                for (index, label) in labels.enumerated() {
                    let dw = pc[0][index] - mac[index]
                    let dl = pc[1][index] - mac[index]
                    if screen != "settings" { worst = max(worst, abs(dw), abs(dl)) }
                    let values = [mac[index], pc[0][index], pc[1][index], dw, dl].map { String(format: "%.1f", $0) }
                    print(([palette, screen, label] + values).joined(separator: "\t"))
                }
            } catch {
                failures.append(String(describing: error))
            }
        }
    }
    if !failures.isEmpty { throw Failure(failures.joined(separator: "\n")) }
    print("Maximum absolute shared-screen error: \(String(format: "%.1f", worst)) px")
    if args.count == 4, let limit = Double(args[3]), worst > limit {
        throw Failure("Shared-screen error exceeded \(limit) px.")
    }
} catch {
    FileHandle.standardError.write(Data("\(error)\n".utf8))
    exit(1)
}
