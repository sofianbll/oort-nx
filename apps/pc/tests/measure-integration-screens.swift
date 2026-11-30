// On macOS: swift measure-integration-screens.swift <Mac> <WebView2 pictures> <WebKitGTK> [max error in px]
// Vision locates the text; the contrast band measures the rendered ink in the PNG.
import Foundation
import ImageIO
import Vision

let page = ["Intégrations", "Sources", "jouer via Steam", "Programmes", "Moteurs", "Services", "en ligne"]
let screens: [(String, [String])] = [
    ("list", page),
    ("settings", ["Intégrations", "Jeux", "Toutes les intégrations"]),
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

// A loose OCR box finds the line, but its upper edge is not a glyph and varies by engine.
func inkBand(_ box: CGRect, in image: CGImage) throws -> ClosedRange<Double> {
    let scale = Double(image.width) / 1440
    let frame = CGRect(x: box.minX * Double(image.width), y: (1 - box.maxY) * Double(image.height),
                       width: box.width * Double(image.width), height: box.height * Double(image.height))
        .insetBy(dx: 0, dy: -6 * scale).integral
        .intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
    guard let crop = image.cropping(to: frame) else { throw Failure("Empty glyph crop: \(box)") }
    let width = crop.width, height = crop.height
    var pixels = [UInt8](repeating: 0, count: width * height)
    let drawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
        guard let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return false }
        context.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))
        return true
    }
    guard drawn else { throw Failure("Cannot read glyph crop: \(box)") }
    let tones = pixels.sorted()
    let background = Int(tones[tones.count / 2])
    let tail = tones.count / 20
    // The ink can also be dark on a blue key, so pick its polarity from the crop.
    let darkInk = background - Int(tones[tail]) > Int(tones[tones.count - 1 - tail]) - background
    let rows = (0..<height).filter { row in
        let hits = pixels[(row * width)..<((row + 1) * width)].filter {
            darkInk ? background - Int($0) >= 44 : Int($0) - background >= 44
        }.count
        return hits >= Int(2 * scale) && hits < width * 9 / 10
    }
    guard let first = rows.first, let last = rows.last else { throw Failure("No text ink in \(box)") }
    return ((frame.minY + Double(first)) / scale)...((frame.minY + Double(last + 1)) / scale)
}

func positions(_ file: URL, labels: [String], screen: String) throws -> [ClosedRange<Double>] {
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
                if let range = text.range(of: label, options: [.caseInsensitive, .diacriticInsensitive]) {
                    let original = candidate.string
                    let start = original.index(original.startIndex, offsetBy: text.distance(from: text.startIndex, to: range.lowerBound))
                    let end = original.index(start, offsetBy: text.distance(from: range.lowerBound, to: range.upperBound))
                    let box = (try? candidate.boundingBox(for: start..<end))?.boundingBox ?? line.boundingBox
                    let imageBox = CGRect(x: region.minX + box.minX * region.width, y: region.minY + box.minY * region.height,
                                          width: box.width * region.width, height: box.height * region.height)
                    do { return try inkBand(imageBox, in: image) }
                    catch { throw Failure("\(file.path), « \(label) »: \(error)") }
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
    print("palette\tscreen\tlandmark\tMac y\tWindows y\tLinux y\tWindows − Mac\tLinux − Mac\tMac ink height\tWindows ink height\tLinux ink height")
    for palette in palettes {
        for (screen, labels) in screens {
            do {
                let mac = try positions(roots[0].appendingPathComponent("\(palette)/\(screen).png"), labels: labels, screen: screen)
                let pc = try roots.dropFirst().map {
                    try positions($0.appendingPathComponent("integrations-\(palette)-\(screen).png"), labels: labels, screen: screen)
                }
                for (index, label) in labels.enumerated() {
                    let bands = [mac[index], pc[0][index], pc[1][index]]
                    let tops = bands.map(\.lowerBound)
                    let dw = tops[1] - tops[0]
                    let dl = tops[2] - tops[0]
                    worst = max(worst, abs(dw), abs(dl))
                    let heights = bands.map { $0.upperBound - $0.lowerBound }
                    let values = (tops + [dw, dl] + heights).map { String(format: "%.1f", $0) }
                    print(([palette, screen, label] + values).joined(separator: "\t"))
                }
            } catch {
                failures.append(String(describing: error))
            }
        }
    }
    if !failures.isEmpty { throw Failure(failures.joined(separator: "\n")) }
    print("Maximum absolute ink-position difference: \(String(format: "%.1f", worst)) px")
    if args.count == 4, let limit = Double(args[3]), worst > limit {
        throw Failure("Ink-position difference exceeded \(limit) px.")
    }
} catch {
    FileHandle.standardError.write(Data("\(error)\n".utf8))
    exit(1)
}
