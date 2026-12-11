import XCTest
import OortLibrary
@testable import OortMac

/// What VoiceOver says of a controller card's corner: the level, whether it charges, the link.
final class ControllerCardSpeechTests: XCTestCase {
    private let english = AppLocale(language: .english, region: "US")
    private let french = AppLocale(language: .french, region: "FR")

    private func spoken(_ power: OortControllerPower, _ context: AppLocale, _ link: ControllerTransport? = nil) -> String {
        OortPowerBadge.spoken(power: power, link: link, context: context)
    }

    func testChargingIsSaid() {
        XCTAssertEqual(spoken(.battery(0.5, charging: true), english, .bluetooth), "Battery: 50%, charging, Bluetooth")
        let said = spoken(.battery(0.5, charging: true), french)
        XCTAssertTrue(said.hasPrefix("Batterie : 50"), said)
        XCTAssertTrue(said.hasSuffix(", en charge"), said)
    }

    func testNotChargingOrNotSayingIsJustTheLevel() {
        XCTAssertEqual(spoken(.battery(0.5, charging: false), english, .usb), "Battery: 50%, USB")
        XCTAssertEqual(spoken(.battery(0.5, charging: nil), english), "Battery: 50%")
    }

    func testUnknownIsTheLevelNotTheBattery() {
        XCTAssertEqual(spoken(.unknown, english), "Battery level unknown")
        XCTAssertEqual(spoken(.unknown, french), "Niveau de batterie inconnu")
    }

    func testKeyboardHasNoBattery() {
        XCTAssertEqual(spoken(.pluggedIn, english), "Plugged in")
        XCTAssertEqual(spoken(.pluggedIn, french), "Toujours branché")
    }
}
