// The app on a simulator, with invented games only: every screen is opened, pictured and audited.
import Vision
import XCTest

final class OortUITests: OortCase {
    /// Everything the system's audit finds, written down with what was on the screen then. What has one answer fails the test;
    /// contrast, text size and clipping are read beside the pictures (the audit also reports words that only wrap or sit on the tab bar).
    private var auditing = false
    private func look(_ screen: String) throws {
        shot(screen)
        guard auditing else { return }
        let answered: XCUIAccessibilityAuditType = [.hitRegion, .sufficientElementDescription, .elementDetection, .trait]
        func run(_ types: XCUIAccessibilityAuditType) throws {
            var dots = 0
            try app.performAccessibilityAudit(for: types) { issue in
                let element = issue.element
                let words = element?.label.prefix(60).replacingOccurrences(of: "\n", with: " ") ?? "-"
                self.note("\(Self.lang)-\(self.pad ? "ipad" : "iphone")-\(screen) | \(issue.auditType.rawValue) \(issue.compactDescription) | \(words) | \(element.map { "\($0.frame)" } ?? "-")", in: "audit.txt")
                // On an iPad the audit reads the cloud's dots behind the Library's titles as text ("Le phare de Br4me •") and names
                // no element; without the dots it says nothing. That one is let through, once: the tour checks the titles itself,
                // and the iPhone's audit of the same screen lets nothing through.
                if self.pad, screen == "a15-library", issue.auditType == .elementDetection, element == nil {
                    dots += 1
                    return dots == 1
                }
                return !answered.contains(issue.auditType)
            }
        }
        // A long screen on a loaded machine can stop the audit before its end: in parts, and each once more.
        for types in [answered, .contrast, [.dynamicType, .textClipped]] as [XCUIAccessibilityAuditType] {
            do { try run(types) } catch {
                note("\(screen) \(types.rawValue): \(error.localizedDescription)", in: "audit-again.txt")
                // What is only read beside the pictures may stay unfinished, and says so; what fails the test may not.
                do { try run(types) } catch {
                    note("\(screen) \(types.rawValue) unfinished", in: "audit-again.txt")
                    if types == answered { throw error }
                }
            }
        }
    }

    // MARK: Tests

    func test01EmptyLibrary() throws {
        try start(.none)
        XCTAssertEqual(UIAccessibility.isReduceMotionEnabled, Self.env["OORT_STILL"] == "still", "Reduce Motion is as asked")
        shows("No game here yet")
        shot("01-empty-home")
        tab("Library")
        shows("No game here yet")
        shot("02-empty-library")
    }

    /// The probe branch only: one screen, one audit, one change of the app at a time.
    func testProbe() throws {
        for variant in [0, 1, 2, 3, 4, 5, 6, 7, 0] {
            try start(.invented, ["-oortProbe", "\(variant)"])
            tab("Library")
            XCTAssertTrue(app.buttons[CaptureGames.all[0].name].firstMatch.waitForExistence(timeout: 15), "variant \(variant)")
            shot("probe-\(variant)")
            note("=== variant \(variant)\n\(app.debugDescription)", in: "probe-tree.txt")
            for pass in 1...2 {
                var found = 0
                do {
                    try app.performAccessibilityAudit(for: .elementDetection) { issue in
                        found += 1
                        self.note("variant \(variant) pass \(pass) | \(issue.detailedDescription) | \(issue.element?.debugDescription ?? "nil")\n\(Self.insides(issue))", in: "probe.txt")
                        return true
                    }
                } catch { note("variant \(variant) pass \(pass) stopped: \(error)", in: "probe.txt") }
                note("variant \(variant) pass \(pass): \(found) issue(s)", in: "probe.txt")
            }
            if variant < 2 { read(XCUIScreen.main.screenshot().image, "variant \(variant)") }
        }
    }

    /// What the audit keeps of an issue and does not say: its instance variables.
    private static func insides(_ issue: NSObject) -> String {
        var lines: [String] = []
        var kind: AnyClass? = type(of: issue)
        while let one = kind, one != NSObject.self {
            var count: UInt32 = 0
            let list = class_copyIvarList(one, &count)
            for index in 0..<Int(count) {
                guard let ivar = list?[index], let name = ivar_getName(ivar).map({ String(cString: $0) }) else { continue }
                let code = ivar_getTypeEncoding(ivar).map { String(cString: $0) } ?? "?"
                let readable = (code.hasPrefix("@") && code != "@?") || code.hasPrefix("{CGRect") || ["q", "Q", "d", "B", "i", "I"].contains(code)
                lines.append("    \(one).\(name) [\(code)] = \(readable ? String(describing: issue.value(forKey: name) ?? "nil").prefix(600) : "-")")
            }
            free(list)
            kind = class_getSuperclass(one)
        }
        return lines.joined(separator: "\n")
    }

    /// What a reader of pictures reads on the screen, as the audit may.
    private func read(_ picture: UIImage, _ name: String) {
        guard let image = picture.cgImage else { return }
        for level in [VNRequestTextRecognitionLevel.accurate, .fast] {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = level
            do {
                try VNImageRequestHandler(cgImage: image).perform([request])
                for one in request.results ?? [] {
                    let box = one.boundingBox, best = one.topCandidates(1).first
                    note("\(name) \(level.rawValue) | \(best?.string ?? "-") | \(best?.confidence ?? 0) | x \(Int(box.minX * 834)) y \(Int((1 - box.maxY) * 1210)) w \(Int(box.width * 834)) h \(Int(box.height * 1210))", in: "probe-read.txt")
                }
            } catch { note("\(name) \(level.rawValue): \(error.localizedDescription)", in: "probe-read.txt") }
        }
    }

    func test02Tour() throws { try tour() }

    func test03ControllersAndSettings() throws { try settings() }

    /// The same screens under the system's accessibility audit, which changes the text size as it goes.
    func test10AuditOfTheEmptyLibrary() throws {
        auditing = true
        try start(.none)
        shows("No game here yet")
        try look("a01-empty-home")
    }
    func test11AuditOfTheTour() throws { auditing = true; try tour() }
    func test12AuditOfTheSettings() throws { auditing = true; try settings() }
    func test13AuditOnItsSide() throws {
        auditing = true
        try start(.invented)
        XCTAssertTrue(button(say("Options")).waitForExistence(timeout: 20))
        XCUIDevice.shared.orientation = .landscapeLeft
        try look("a30-home-landscape")
        tap(button(say("Game page")), "the game page")
        try look("a31-game-landscape")
    }

    private func tour() throws {
        let a = auditing ? "a" : ""
        try start(.invented)
        XCTAssertTrue(button(say("Game page")).waitForExistence(timeout: 20), "a game is shown")
        try look(a + "10-home")
        if !pad, !auditing {
            let before = app.staticTexts.allElementsBoundByIndex.map(\.label)
            app.swipeLeft()
            shot("11-home-swiped")
            XCTAssertNotEqual(before, app.staticTexts.allElementsBoundByIndex.map(\.label), "the carousel changes the game")
            app.swipeRight()
            Thread.sleep(forTimeInterval: 1)
        }
        tap(button(say("Game page")), "the game page")
        shows("Version")
        try look(a + "12-game")
        if !auditing {
            app.swipeUp()
            shot("13-game-more")
            app.swipeDown(velocity: .fast)
        }
        back()
        tap(button(say("Options")), "Options")
        try look(a + "14-options")
        back()
        tab("Library")
        XCTAssertTrue(app.buttons[CaptureGames.all[0].name].firstMatch.waitForExistence(timeout: 15))
        // Every title an iPad shows is there to be read, whatever the audit makes of the dots behind it.
        if pad { for game in CaptureGames.all { XCTAssertTrue(app.buttons[game.name].firstMatch.exists, "\(game.name) is read") } }
        try look(a + "15-library")
        if auditing { return }
        // A narrow iPad puts the bar's buttons in one menu.
        if !button(say("Sort")).waitForExistence(timeout: 3) {
            tap(app.navigationBars.buttons.matching(NSPredicate(format: "label IN {'More', 'Plus', 'Autres', 'Autre', 'Suite'} OR identifier CONTAINS 'verflow'")).firstMatch, "the bar's menu")
        }
        tap(button(say("Sort")), "Sort")
        shot("16-sort")
        tap(button(say("Name")), "by name")
        Thread.sleep(forTimeInterval: 1)
        shot("17-library-by-name")
        func x(_ name: String) -> CGPoint { app.buttons[name].firstMatch.frame.origin }
        XCTAssertLessThan(x("Aimant").y * 10_000 + x("Aimant").x, x("Collines rouges").y * 10_000 + x("Collines rouges").x, "by name")
        let search = app.searchFields.firstMatch
        if !search.waitForExistence(timeout: 2) {
            let glass = app.navigationBars.buttons.matching(NSPredicate(format: "label IN {'Search', 'Rechercher', 'Recherche'}")).firstMatch
            if glass.waitForExistence(timeout: 2) { glass.tap() } else { app.swipeDown() }
        }
        XCTAssertTrue(search.waitForExistence(timeout: 5), "the search field")
        search.tap()
        search.typeText("zzz")
        shot("18-search-none")
    }

    private func settings() throws {
        let a = auditing ? "a" : ""
        try start(.invented)
        tab("Controllers")
        shows("Touch controls")
        // The simulator may lend the Mac's keyboard as a controller; with none the row says so.
        if app.staticTexts["Gamepad"].exists || !row("Try the buttons").isEnabled { note("controllers: \(app.staticTexts.allElementsBoundByIndex.prefix(8).map(\.label))", in: "words.txt") }
        try look(a + "20-controllers")
        tap(row("What each button sends"), "the buttons")
        shows("Buttons are named as on a Switch controller, by where they are.", 5)
        try look(a + "21-mapping")
        back()
        if !auditing, row("Try the buttons").isEnabled {
            tap(row("Try the buttons"), "the pad test")
            shows("Hold the bottom or right button to close.")
            shot("26-pad-test")
            back()
        }
        tab("Settings")
        shows("Data and saves")
        try look(a + "22-settings")
        let sounds = app.switches[say("Sounds")].firstMatch
        for _ in 0..<6 where !(sounds.exists && sounds.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(sounds.exists, "the sounds switch")
        let was = sounds.value as? String
        sounds.tap()
        XCTAssertNotEqual(was, sounds.value as? String, "the switch changes")
        sounds.tap()
        for _ in 0..<4 { app.swipeUp() }
        shows("0.1.0-alpha.2")
        try look(a + "23-settings-end")
        tap(row("Thanks and licences"), "the credits")
        shows("NX2Apple")
        shows("Selene")
        try look(a + "24-credits")
        tap(row("Every notice, in full"), "the notices")
        shows("Permission is hereby granted")
        try look(a + "25-notices")
    }

    func test04Landscape() throws {
        try start(.invented)
        XCTAssertTrue(button(say("Options")).waitForExistence(timeout: 20))
        XCUIDevice.shared.orientation = .landscapeLeft
        shot("30-home-landscape")
        tap(button(say("Game page")), "the game page")
        shot("31-game-landscape")
        back()
        tap(button(say("Options")), "Options")
        shot("32-options-landscape")
        back()
        tab("Library")
        shot("33-library-landscape")
        tab("Controllers")
        shot("34-controllers-landscape")
        tab("Settings")
        shot("35-settings-landscape")
        XCUIDevice.shared.orientation = .landscapeRight
        shot("36-settings-landscape-right")
    }

    func test05LargestText() throws {
        try start(.invented, ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label == %@", say("Options"))).firstMatch.waitForExistence(timeout: 20))
        shot("40-home-large")
        app.swipeUp()
        shot("41-home-large-end")
        tap(button(say("Game page")), "the game page")
        shot("42-game-large")
        app.swipeUp()
        shot("43-game-large-more")
        app.swipeDown(velocity: .fast)
        app.swipeDown(velocity: .fast)
        back()
        tap(button(say("Options")), "Options")
        shot("44-options-large")
        back()
        tab("Library")
        shot("45-library-large")
        tab("Controllers")
        shot("46-controllers-large")
        tab("Settings")
        XCTAssertTrue(app.navigationBars[say("Settings")].waitForExistence(timeout: 5), "the Settings page opened")
        shot("47-settings-large")
        XCUIDevice.shared.orientation = .landscapeLeft
        tab("Home")
        XCTAssertTrue(button(say("Game page")).waitForExistence(timeout: 5), "Spotlight opened in landscape")
        shot("48-home-large-landscape")
        try start(.none, ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        XCUIDevice.shared.orientation = .portrait
        shot("49-empty-large")
    }

    func test06AGameStartsAndComesBack() throws {
        try start(.invented)
        let name = CaptureGames.all[0].name
        tab("Library")
        tap(app.buttons[name].firstMatch, name)
        tap(button(say("Play")), "Play")
        let game = app.staticTexts["Invented game main, save ready"]
        XCTAssertTrue(game.waitForExistence(timeout: 30), "the invented game runs")
        shot("50-invented-game")
        tap(button("Quit the invented game"), "Quit")
        XCTAssertTrue(button(say("Play")).waitForExistence(timeout: 20), "the library is back")
        shot("51-back-in-library")
        tap(button(say("Play")), "Play again")
        XCTAssertTrue(game.waitForExistence(timeout: 30), "it starts a second time")
        tap(button("Quit the invented game"), "Quit")
        XCTAssertTrue(button(say("Play")).waitForExistence(timeout: 20))
    }

    func test07CodeThatCannotBeLoadedIsSaid() throws {
        try start(.invented)
        let name = CaptureGames.all[1].name
        tab("Library")
        tap(app.buttons[name].firstMatch, name)
        tap(button(say("Play")), "Play")
        XCTAssertTrue(waitForQuestion(), "the refusal is said")
        note("refused start: \(questionWords)", in: "words.txt")
        shot("52-code-refused")
        agree()
        XCTAssertTrue(button(say("Play")).waitForExistence(timeout: 10))
    }

    func test08AFolderThatIsNoGameIsRefused() throws {
        try start(.none) { documents in
            let folder = documents.appendingPathComponent("Not a game.framework")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data("nothing".utf8).write(to: folder.appendingPathComponent("readme.txt"))
        }
        tap(button(say("Add a game")), "Add a game")
        let place = app.cells.matching(NSPredicate(format: "identifier BEGINSWITH 'Oort NX'")).firstMatch
        let target = app.cells.matching(NSPredicate(format: "label BEGINSWITH 'Not a game' OR identifier BEGINSWITH 'Not a game'")).firstMatch
        if !target.waitForExistence(timeout: 20), !place.exists {
            let browse = app.buttons.matching(NSPredicate(format: "label IN {'Browse', 'Explorer', 'Parcourir'}")).firstMatch
            if browse.waitForExistence(timeout: 10) { browse.tap() }
            let device = app.cells.matching(NSPredicate(format: "label BEGINSWITH 'On My' OR label BEGINSWITH 'Sur mon' OR identifier CONTAINS 'LocalStorage'")).firstMatch
            if !place.waitForExistence(timeout: 5), device.waitForExistence(timeout: 5) { device.tap() }
        }
        // The picker answers late: the folder is opened when it can be, then read.
        for _ in 0..<4 where !target.exists {
            // On its picture: a tap on its name does not open it.
            if place.waitForExistence(timeout: 15), place.isHittable { place.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap() }
            _ = target.waitForExistence(timeout: 12)
        }
        Thread.sleep(forTimeInterval: 1)
        shot("54-picker-folder")
        note(app.debugDescription, in: "picker.txt")
        if target.exists {
            target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
            Thread.sleep(forTimeInterval: 2)
        } else {
            note("the picker stayed on its first folder, which is no game either", in: "words.txt")
        }
        // A framework is picked at a tap; a folder is entered, then opened.
        let open = app.buttons["DOCPicker.actionButton"].firstMatch
        if open.waitForExistence(timeout: 5), open.isEnabled, open.isHittable { open.tap() }
        shows("This is not a game built for Oort NX. Pick a folder that ends in .framework.")
        shot("55-import-refused")
        agree()
        shows("No game here yet")
    }

    func test09ADamagedGameSaysWhy() throws {
        try start(.invented) { documents in
            let manifest = documents.appendingPathComponent("Frameworks/DmGame\(CaptureGames.all[2].id).framework/game.manifest.json")
            try Data("{\"schema\": 99}".utf8).write(to: manifest)
        }
        tab("Library")
        shot("56-library-damaged")
        tab("Home")
        shot("57-home-damaged")
        XCTAssertEqual(app.state, .runningForeground)
    }
}
