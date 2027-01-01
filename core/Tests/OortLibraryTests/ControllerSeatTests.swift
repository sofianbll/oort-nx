import XCTest
@testable import OortLibrary

final class ControllerSeatTests: XCTestCase {
    private let alex = LocalProfile(name: "Alex", look: .init(.init()))
    private let camille = LocalProfile(name: "Camille", look: .init(.init()))
    private let sam = LocalProfile(name: "Sam", look: .init(.init()))
    private let pro = ConnectedPlayerController(id: "pro", stableID: "hid:pro", modelKey: "pro")
    private let xbox = ConnectedPlayerController(id: "xbox", stableID: "hid:xbox", modelKey: "xbox")
    private let third = ConnectedPlayerController(id: "third", stableID: "hid:third", modelKey: "xbox")

    /// « 1 Alex », « 2 guest » or « – nobody » for each controller, in order.
    private func seats(_ connected: [ConnectedPlayerController], _ plan: PlayerPlan?, keyboard: Bool = false,
                       active: LocalProfile? = nil) -> [String] {
        ControllerSeat.all(connected, plan: plan, profiles: [alex, camille, sam], active: active ?? alex,
                           keyboardOwnsPlayerOne: keyboard).map { seat in
            let name = switch seat.holder {
            case .profile(let profile): profile.name
            case .guest: "guest"
            case .nobody: "nobody"
            }
            return "\(seat.id) \(seat.number.map(String.init) ?? "–") \(name)"
        }
    }

    private func taking(_ pad: ConnectedPlayerController, by profile: LocalProfile?, place: Int? = nil,
                        among connected: [ConnectedPlayerController], _ plan: PlayerPlan?, keyboard: Bool = false,
                        active: LocalProfile? = nil) -> PlayerPlan? {
        PlayerPlan.taking(pad, by: profile?.id, place: place, among: connected, in: plan, active: (active ?? alex).id,
                          keyboardOwnsPlayerOne: keyboard)
    }

    func testWhoOpensTheirProfileIsPlayerOneAfterAnAnswerAboutMyself() throws {
        let both = [pro, xbox]
        let mine = try XCTUnwrap(taking(xbox, by: alex, among: both, nil))
        XCTAssertEqual(seats([xbox], mine, active: camille), ["xbox 1 Camille"])
        XCTAssertEqual(seats([pro], mine, active: camille), ["pro 1 Camille"])
        XCTAssertEqual(seats([xbox, third], mine, active: camille), ["xbox 1 Camille", "third 2 guest"])
        XCTAssertEqual(seats(both, mine), ["xbox 1 Alex", "pro – nobody"], "And Alex again when he is back")
        XCTAssertNil(taking(xbox, by: camille, among: [xbox], mine, active: camille), "She is already player 1: nothing to save")
        // An answer about a friend does not write who uses Oort that day.
        let friend = try XCTUnwrap(taking(third, by: sam, among: [xbox, third], mine, active: camille))
        XCTAssertEqual(seats([xbox, third], friend, active: camille), ["xbox 1 Camille", "third 2 Sam"])
        XCTAssertEqual(seats([xbox, third], friend), ["xbox 1 Alex", "third 2 Sam"])
        // She plays with her own controller: each keeps theirs, whoever opened Oort.
        let two = try XCTUnwrap(taking(pro, by: camille, among: both, mine))
        XCTAssertEqual(seats(both, two, active: camille), ["xbox 1 Alex", "pro 2 Camille"])
    }

    /// Every mix of who opened Oort, which controllers are on, the switch and the answer: the card says what the question said.
    /// From nothing or from places of 0.6.3, and with controllers that connect without an answer.
    func testTheAnswerIsOnTheCardWhoeverOpenedOort() throws {
        let people = [alex, camille, sam], pads = [pro, xbox, third]
        /// The same mixes at each run.
        struct Dice: RandomNumberGenerator {
            var state: UInt64 = 1
            mutating func next() -> UInt64 {
                state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return state
            }
        }
        var plan: PlayerPlan?, random = Dice(), oldAlone = 0, arrivals = 0
        defer { XCTAssertTrue((testRun?.failureCount ?? 0) > 0 || oldAlone > 50 && arrivals > 500, "\(oldAlone) alone, \(arrivals) arrivals") }
        for step in 0..<20_000 {
            let connected = pads.filter { _ in Bool.random(using: &random) }, active = people.randomElement(using: &random)!
            guard let pad = connected.randomElement(using: &random) else { continue }
            if step.isMultiple(of: 7) { plan = PlayerPlan.everyControllerIsPlayerOne(Bool.random(using: &random), in: plan) ?? plan }
            let keyboard = Int.random(in: 0..<4, using: &random) == 0
            if step.isMultiple(of: 50) { plan = nil }
            if step % 50 == 25 {
                var old = PlayerPlan(mode: [.inOrder, .pressToJoin, .merge].randomElement(using: &random)!)
                let owners = people.shuffled(using: &random)
                for (index, own) in pads.shuffled(using: &random).prefix(Int.random(in: 1...3, using: &random)).enumerated() {
                    try old.set(.init(profileID: owners[index].id, controller: .init(stableID: own.stableID)), at: index + 1)
                }
                plan = old
                if connected.count == 1, !keyboard {
                    oldAlone += 1
                    XCTAssertEqual(seats(connected, old, active: active), ["\(pad.id) 1 \(active.name)"], "\(step) \(old)")
                }
            }
            if step.isMultiple(of: 2), connected.count > 1 {
                // It connects beside the others, and its question is left for later.
                let connected = connected.filter { $0.id != pad.id } + [pad]
                plan = plan?.withoutGuests(of: [pad])
                plan = PlayerPlan.goingOn(beside: pad.id, among: connected, in: plan, active: active.id, keyboardOwnsPlayerOne: keyboard) ?? plan
                let now = plan?.now(active.id, among: connected, keyboardOwnsPlayerOne: keyboard)
                let place = ControllerPlayerNumbers.places(connected, plan: now, keyboardOwnsPlayerOne: keyboard)[pad.id]
                if case .ask = ControllerWelcome.of(pad.id, among: connected, plan: plan, keyboardOwnsPlayerOne: keyboard, profiles: people,
                                                    knowing: [], active: active.id) {
                    plan = PlayerPlan.joining(pad.id, among: connected, in: plan, active: active.id, keyboardOwnsPlayerOne: keyboard) ?? plan
                    func name(_ left: [ConnectedPlayerController]) -> String? {
                        seats(left, plan, keyboard: keyboard, active: active).first { $0.hasPrefix(pad.id) }
                    }
                    let note = "\(step) \(pad.id) arrives for \(active.name) among \(connected.map(\.id)): \(String(describing: now))"
                    XCTAssertTrue(["guest", "nobody"].contains { name(connected)?.hasSuffix($0) == true }, note)
                    // Then player 1's goes off. At the place of somebody who is away, a guest is not written (`joining`).
                    let first = seats(connected, plan, keyboard: keyboard, active: active).first
                    let left = connected.filter { $0.id == pad.id || first?.hasPrefix($0.id) != true }
                    if left.count > 1, place != nil, place == 1 || now.holder(at: place!, active: active.id) == nil {
                        arrivals += 1
                        XCTAssertTrue(["guest", "nobody"].contains { name(left)?.hasSuffix($0) == true }, "Without player 1: " + note)
                    }
                }
                if (testRun?.failureCount ?? 0) > 0 { return }
            }
            let person = (people + [nil]).randomElement(using: &random)!, before = plan
            if keyboard, step.isMultiple(of: 3), plan?.mode != .merge {
                plan = PlayerPlan.takingKeyboard(by: person?.id, among: connected, in: plan, active: active.id) ?? plan
                let now = plan?.now(active.id, among: connected, keyboardOwnsPlayerOne: true)
                XCTAssertEqual(PlayerPlan.profile(at: 1, in: now, profiles: people, active: active), person, "\(step) on the keyboard")
            }
            func cards() -> [ControllerSeat] {
                ControllerSeat.all(connected, plan: plan, profiles: people, active: active, keyboardOwnsPlayerOne: keyboard)
            }
            let was = cards()
            let number = PlayerPlan.cardNumber(of: person?.id, taking: pad, among: connected, in: plan, active: active.id,
                                               keyboardOwnsPlayerOne: keyboard)
            plan = taking(pad, by: person, among: connected, plan, keyboard: keyboard, active: active) ?? plan
            let all = cards(), seat = try XCTUnwrap(all.first { $0.id == pad.id })
            let note = "\(step) \(pad.id) \(person?.name ?? "guest") for \(active.name)\(keyboard ? " on the keyboard" : "") among " +
                "\(connected.map(\.id)): \(String(describing: before))"
            XCTAssertEqual(seat.holder, person.map { .profile($0) } ?? .guest, note)
            XCTAssertEqual(seat.number, number, note)
            let kept = (plan?.slots.values).map(Array.init) ?? []
            let keys = kept.flatMap { ([$0.controller].compactMap { $0 } + ($0.setAside ?? [])).compactMap(\.stableID) }
            XCTAssertEqual(Set(keys).count, keys.count, "A controller is at one place. " + note)
            let named = kept.compactMap(\.profileID)
            XCTAssertEqual(Set(named).count, named.count, "A player is at one place. " + note)
            if (testRun?.failureCount ?? 0) > 0 { return }
            guard plan?.mode != .merge else { continue }
            var holders = all.compactMap { if case .profile(let profile) = $0.holder { profile.id } else { nil } }
            if keyboard {
                let now = plan?.now(active.id, among: connected, keyboardOwnsPlayerOne: true)
                holders += [PlayerPlan.profile(at: 1, in: now, profiles: people, active: active)?.id].compactMap { $0 }
            }
            XCTAssertEqual(Set(holders).count, holders.count, "Nobody twice. " + note)
            for other in was where other.id != pad.id && before?.mode != .merge {
                guard case .profile(let profile) = other.holder, profile != person else { continue }
                XCTAssertEqual(all.first { $0.id == other.id }?.holder, other.holder, "The others keep their names. " + note)
            }
            if (testRun?.failureCount ?? 0) > 0 { return }
        }
    }

    func testThePlayerOneOfAnotherDayKeepsTheirNameAndControllerForLater() throws {
        let lent = try XCTUnwrap(taking(pro, by: camille, among: [pro, xbox], nil))
        // Another day, without Camille: Alex says who plays with the third one.
        let plan = try XCTUnwrap(taking(third, by: sam, among: [xbox, third], lent))
        XCTAssertEqual(seats([xbox, third], plan), ["xbox 1 Alex", "third 2 Sam"])
        XCTAssertEqual(seats([xbox, third, pro], plan), ["xbox 1 Alex", "third 2 Sam", "pro 3 Camille"])
    }

    func testAloneTheAnswerAboutAnotherControllerSaysNothing() throws {
        // Alex lends the place of player 1, then plays alone with his own controller.
        let lent = try XCTUnwrap(taking(pro, by: camille, among: [pro, xbox], nil))
        XCTAssertEqual(seats([pro], lent), ["pro 1 Camille"], "Said about this very controller")
        XCTAssertEqual(seats([xbox], lent), ["xbox 1 Alex"])
        XCTAssertNil(lent.now(alex.id, among: []).slot(1), "On the keyboard too")
        XCTAssertEqual(seats([xbox, third], lent), ["xbox 1 Alex", "third 2 guest"], "Nobody else carries Camille's name")
        let apart = try XCTUnwrap(taking(pro, by: alex, among: [pro], nil, keyboard: true))
        XCTAssertEqual(seats([pro], apart), ["pro 1 Alex"], "The keyboard no longer plays on its own")
    }

    /// Places set in 0.6.3 say who was player 1, not who used Oort: it was the same person.
    func testThePlayerOneOfAnOldPlanIsWhoUsesOortNow() throws {
        var old = PlayerPlan(mode: .inOrder)
        try old.set(.init(profileID: alex.id, controller: .init(stableID: "hid:pro")), at: 1)
        XCTAssertEqual(seats([pro], old, active: camille), ["pro 1 Camille"])
        XCTAssertEqual(seats([xbox], old, active: camille), ["xbox 1 Camille"])
        XCTAssertEqual(seats([pro, xbox], old, active: camille), ["pro 1 Camille", "xbox 2 guest"])
        XCTAssertEqual(seats([pro, xbox], old), ["pro 1 Alex", "xbox 2 guest"], "And Alex again when he is back")
        XCTAssertEqual(old.now(nil, among: [pro]), old, "Without knowing who uses Oort, as it is")
        try old.set(.init(profileID: camille.id, controller: .init(stableID: "hid:xbox")), at: 2)
        XCTAssertEqual(seats([pro, xbox], old, active: camille), ["pro 1 Alex", "xbox 2 Camille"], "Each keeps their own")
        let lent = taking(xbox, by: nil, among: [pro, xbox], old, active: camille)
        XCTAssertEqual(seats([pro, xbox], lent, active: camille), ["pro 1 Alex", "xbox 2 guest"], "She lends hers: his stays his")
        for mode in [PlayerControllerMode.inOrder, .pressToJoin, .merge] {
            old.mode = mode
            for pad in [pro, xbox] {
                XCTAssertEqual(seats([pad], old, active: camille), ["\(pad.id) 1 Camille"], "\(mode)")
                XCTAssertEqual(seats([pad], old), ["\(pad.id) 1 Alex"], "\(mode)")
            }
        }
    }

    /// A guest who turns a controller on while player 1's is off: the others move up, and nobody carries player 1's name.
    func testAGuestWhoArrivesWithoutPlayerOneHasNoName() throws {
        let two = try XCTUnwrap(taking(xbox, by: camille, among: [pro, xbox], nil))
        func arrives(_ connected: [ConnectedPlayerController], _ plan: PlayerPlan?) -> PlayerPlan? {
            PlayerPlan.joining(connected.last!.id, among: connected, in: plan, active: alex.id)
        }
        let plan = try XCTUnwrap(arrives([xbox, third], two))
        XCTAssertEqual(seats([xbox, third], plan), ["xbox 1 Camille", "third 2 guest"])
        XCTAssertEqual(seats([xbox, third, pro], plan), ["pro 1 Alex", "xbox 2 Camille", "third 3 guest"])
        XCTAssertEqual(seats([xbox, third], taking(third, by: alex, among: [xbox, third], plan)), ["third 1 Alex", "xbox 2 Camille"])
        XCTAssertNil(arrives([xbox, pro], two), "Player 1's own")
        XCTAssertNil(arrives([xbox, third], PlayerPlan.everyControllerIsPlayerOne(true, in: two)))
        let blank = ConnectedPlayerController(id: "blank", modelKey: "same")
        XCTAssertNil(arrives([xbox, blank], two), "It cannot be written")
    }

    func testPlayersKeepTheirNamesWhenPlayerOneIsOff() throws {
        let all = [pro, xbox, third]
        let two = try XCTUnwrap(taking(xbox, by: camille, among: all, nil))
        let plan = try XCTUnwrap(taking(third, by: sam, among: all, two))
        XCTAssertEqual(seats(all, plan), ["pro 1 Alex", "xbox 2 Camille", "third 3 Sam"])
        XCTAssertEqual(seats([third, xbox], plan), ["xbox 1 Camille", "third 2 Sam"])
        XCTAssertEqual(ControllerPlayerNumbers.assign([third, xbox], plan: plan), ["xbox": 1, "third": 2])
        XCTAssertEqual(PlayerPlan.forGame(with: [third, xbox], plan: plan, profiles: [alex, camille, sam], active: alex)
            .slots.mapValues(\.profileID), [1: camille.id, 2: sam.id])
        XCTAssertEqual(seats([third], plan), ["third 1 Alex"], "One controller is who uses Oort")
    }

    func testAFriendsControllerIsNotPutDownByThePlayerItStoodInFor() throws {
        func back(_ joined: Set<String>) -> PlayerPlan? {
            PlayerPlan.taking(pro, by: alex.id, place: 2, among: [xbox, pro], joined: joined, in: nil, active: alex.id)
        }
        XCTAssertEqual(seats([xbox, pro], back(["xbox"])), ["pro 1 Alex", "xbox 2 guest"])
        XCTAssertEqual(seats([xbox, pro], back([])), ["pro 1 Alex", "xbox – nobody"])
    }

    func testWithEveryControllerOnPlayerOneANewPlayerIsPlayerOne() throws {
        let both = [pro, xbox]
        func merged(_ plan: PlayerPlan?) throws -> PlayerPlan { try XCTUnwrap(PlayerPlan.everyControllerIsPlayerOne(true, in: plan)) }
        func off(_ plan: PlayerPlan?) -> PlayerPlan? { PlayerPlan.everyControllerIsPlayerOne(false, in: plan) }
        for plan in [try merged(nil), try merged(taking(xbox, by: camille, among: both, nil))] {
            for pad in both {
                XCTAssertEqual(PlayerPlan.number(of: camille.id, taking: pad, among: both, in: plan, active: alex.id), 1)
                XCTAssertNil(taking(pad, by: alex, among: both, plan), "He is player 1 already")
                let next = try XCTUnwrap(taking(pad, by: camille, among: both, plan))
                XCTAssertEqual(seats(both, next), ["pro 1 Camille", "xbox 1 Camille"])
            }
            let guest = try XCTUnwrap(taking(xbox, by: nil, among: both, plan))
            XCTAssertEqual(seats(both, guest), ["pro 1 guest", "xbox 1 guest"])
            XCTAssertEqual(seats(both, off(guest)), ["xbox 1 guest", "pro 2 Alex"])
            XCTAssertEqual(seats(both, off(taking(xbox, by: camille, among: both, plan))), ["xbox 1 Camille", "pro 2 Alex"],
                           "Off, each still has their own controller")
        }
        // The one Alex put down goes to Camille.
        let down = try merged(taking(xbox, by: alex, among: both, nil))
        XCTAssertEqual(seats(both, off(taking(pro, by: camille, among: both, down))), ["pro 1 Camille", "xbox 2 Alex"])
    }

    func testWithoutAPlanTheFirstControllerIsWhoUsesOortAndTheOthersAreGuests() {
        XCTAssertEqual(seats([], nil), [])
        XCTAssertEqual(seats([pro, xbox], nil), ["pro 1 Alex", "xbox 2 guest"])
        XCTAssertEqual(seats([pro, xbox], nil, keyboard: true), ["pro 2 guest", "xbox 3 guest"])
    }

    func testTakingAnotherControllerKeepsTheNumberAndLeavesTheOldOneToNobody() throws {
        let both = [pro, xbox]
        let plan = try XCTUnwrap(taking(xbox, by: alex, among: both, nil))
        XCTAssertEqual(seats(both, plan), ["xbox 1 Alex", "pro – nobody"])
        XCTAssertEqual(ControllerPlayerNumbers.assign(both, plan: plan), ["xbox": 1], "The lights and the launch read this")
        XCTAssertNil(taking(xbox, by: alex, among: both, plan), "The same answer saves nothing")
        // The other one falls asleep: the one that was put down plays for Alex, with no question about it.
        XCTAssertEqual(seats([pro], plan), ["pro 1 Alex"])
        XCTAssertEqual(seats([pro, third], plan), ["pro 1 Alex", "third 2 guest"])
        // And back again.
        XCTAssertEqual(seats(both, taking(pro, by: alex, among: both, plan)), ["pro 1 Alex", "xbox – nobody"])
    }

    func testAnotherPlayerTakesTheControllerThatWasNobodys() throws {
        let all = [pro, xbox, third]
        let two = try XCTUnwrap(taking(third, by: camille, place: 2, among: [pro, third], nil))
        let plan = try XCTUnwrap(taking(xbox, by: alex, among: all, two))
        XCTAssertEqual(seats(all, plan), ["xbox 1 Alex", "third 2 Camille", "pro – nobody"])
        XCTAssertEqual(PlayerPlan.number(of: sam.id, taking: pro, among: all, in: plan, active: alex.id), 3)
        XCTAssertEqual(seats(all, taking(pro, by: sam, among: all, plan)), ["xbox 1 Alex", "third 2 Camille", "pro 3 Sam"])
        XCTAssertEqual(seats(all, taking(pro, by: nil, among: all, plan)), ["xbox 1 Alex", "third 2 Camille", "pro 3 guest"])
        // Camille prefers it: she stays player 2.
        XCTAssertEqual(PlayerPlan.number(of: camille.id, taking: pro, among: all, in: plan, active: alex.id), 2)
        XCTAssertEqual(seats(all, taking(pro, by: camille, among: all, plan)), ["xbox 1 Alex", "pro 2 Camille", "third – nobody"])
    }

    func testTakingSomebodysControllerEndsTheirPlace() throws {
        let both = [pro, xbox]
        let plan = try XCTUnwrap(taking(xbox, by: camille, among: both, nil))
        XCTAssertEqual(seats(both, plan), ["pro 1 Alex", "xbox 2 Camille"])
        let next = try XCTUnwrap(taking(xbox, by: alex, among: both, plan))
        XCTAssertEqual(seats(both, next), ["xbox 1 Alex", "pro – nobody"])
        XCTAssertEqual(seats([pro, xbox, third], next), ["xbox 1 Alex", "third 2 guest", "pro – nobody"],
                       "Nobody else carries Camille's name")
        // Player 2 takes player 1's only controller: somebody is still player 1, and it is who holds it.
        XCTAssertEqual(PlayerPlan.number(of: camille.id, taking: pro, among: both, in: plan, active: alex.id), 1)
        XCTAssertEqual(seats(both, taking(pro, by: camille, among: both, plan)), ["pro 1 Camille", "xbox – nobody"])
    }

    func testAnAnswerFollowsThePlaceTheQuestionShowed() throws {
        // Alex's controller fell asleep while the question was open.
        XCTAssertEqual(PlayerPlan.number(of: camille.id, taking: xbox, place: 2, among: [xbox], in: nil, active: alex.id), 2)
        XCTAssertEqual(seats([pro, xbox], taking(xbox, by: camille, place: 2, among: [xbox], nil)), ["pro 1 Alex", "xbox 2 Camille"])
        XCTAssertEqual(seats([xbox], taking(xbox, by: alex, place: 2, among: [xbox], nil)), ["xbox 1 Alex"])
    }

    func testAGuestAtPlaceOneIsWritten() throws {
        XCTAssertEqual(seats([pro, xbox], taking(pro, by: nil, among: [pro, xbox], nil)), ["pro 1 guest", "xbox 2 guest"])
        let plan = try XCTUnwrap(taking(xbox, by: nil, among: [pro, xbox], nil))
        XCTAssertEqual(seats([pro, xbox], plan), ["pro 1 Alex", "xbox 2 guest"])
        XCTAssertNil(taking(xbox, by: nil, among: [pro, xbox], plan), "The same answer saves nothing")
    }

    func testWhoLeavesTheKeyboardForAControllerIsNotTwoPlayers() throws {
        let plan = try XCTUnwrap(taking(pro, by: alex, among: [pro], nil, keyboard: true))
        XCTAssertEqual(seats([pro], plan, keyboard: true), ["pro 2 Alex"])
        XCTAssertNil(PlayerPlan.profile(at: 1, in: plan, profiles: [alex], active: alex), "The keyboard is a guest's")
    }

    func testAControllerWithoutAnIdentityTakesThePlaceAndTheKnownOneComesBack() throws {
        let blank = ConnectedPlayerController(id: "blank", modelKey: "same")
        let plan = try XCTUnwrap(taking(blank, by: alex, among: [pro, blank], nil))
        XCTAssertEqual(seats([pro, blank], plan), ["blank 1 Alex", "pro – nobody"])
        XCTAssertEqual(seats([pro], plan), ["pro 1 Alex"])
    }

    func testEightPlayersAndAProfileThatIsGone() throws {
        let pads = (1...9).map { ConnectedPlayerController(id: "\($0)", stableID: "hid:\($0)") }
        XCTAssertEqual(seats(pads, nil).suffix(2), ["8 8 guest", "9 – nobody"])
        XCTAssertNil(taking(pads[8], by: camille, among: pads, nil), "No ninth player")
        // Player 1 may take the ninth controller: theirs is then nobody's.
        let plan = try XCTUnwrap(taking(pads[8], by: alex, among: pads, nil))
        XCTAssertEqual(seats(pads, plan).first, "9 1 Alex")
        XCTAssertEqual(seats(pads, plan).last, "1 – nobody")
        let gone = LocalProfile(name: "Gone", look: .init(.init()))
        XCTAssertEqual(seats([pro, xbox], taking(xbox, by: gone, among: [pro, xbox], nil)), ["pro 1 Alex", "xbox 2 guest"])
    }

    func testAllControllersOnPlayerOneKeepsThePlayers() throws {
        XCTAssertNil(PlayerPlan.everyControllerIsPlayerOne(false, in: nil), "Off at the start: nothing to save")
        let first = try XCTUnwrap(PlayerPlan.everyControllerIsPlayerOne(true, in: nil))
        XCTAssertEqual(seats([pro, xbox], first), ["pro 1 Alex", "xbox 1 Alex"])

        let plan = try XCTUnwrap(taking(xbox, by: camille, among: [pro, xbox], nil))
        XCTAssertNil(PlayerPlan.everyControllerIsPlayerOne(false, in: plan), "An old order of controllers is not rewritten")
        let on = try XCTUnwrap(PlayerPlan.everyControllerIsPlayerOne(true, in: plan))
        XCTAssertTrue(on.everyControllerIsPlayerOne)
        XCTAssertEqual(on.slots, plan.slots)
        XCTAssertEqual(seats([pro, xbox], on), ["pro 1 Alex", "xbox 1 Alex"])
        let off = try XCTUnwrap(PlayerPlan.everyControllerIsPlayerOne(false, in: on))
        XCTAssertEqual(seats([pro, xbox], off), ["pro 1 Alex", "xbox 2 Camille"])
    }

    func testWhatWasPutDownIsSavedAndAnOldPlanStaysAsItWas() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString)/players.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) } // ignored: a test's own folder
        let plan = try XCTUnwrap(taking(xbox, by: alex, among: [pro, xbox], nil))
        try PlayerPlanStore(url: url).save(plan)
        XCTAssertEqual(try PlayerPlanStore(url: url).load(), plan)
        XCTAssertEqual(try JSONDecoder().decode(PlayerPlan.self, from: JSONEncoder().encode(plan)), plan, "In the settings too")
        let back = try XCTUnwrap(taking(pro, by: camille, among: [pro, xbox], plan))
        try PlayerPlanStore(url: url).save(back)
        XCTAssertEqual(try PlayerPlanStore(url: url).load(), back)
        XCTAssertFalse(try String(contentsOf: url, encoding: .utf8).contains("setAside"))
    }
}
