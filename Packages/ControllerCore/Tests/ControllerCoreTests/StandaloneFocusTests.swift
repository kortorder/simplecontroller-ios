import Foundation
import XCTest
@testable import ControllerCore

final class StandaloneFocusTests: XCTestCase {
    private let focus = ProfileControl(name: "Focus", actions: [.leftStickClick, .rightStickClick], tapToHoldEnabled: true)
    private let run = ProfileControl(name: "Run LS", payload: "X360LS", tapToHoldEnabled: true)
    private let click = ProfileControl(name: "RS click", payload: "X360RS", tapToHoldEnabled: true)
    private func layout(_ controls: [ProfileControl]) throws -> ControllerProfile {
        let placement = controls.map { ProfilePlacement(id: $0.id, position: .init(x: 0.5, y: 0.5)) }
        return try ControllerProfile(controls: controls, portrait: placement, landscape: placement)
    }

    func testEveryTapClicksBothSticksAndReleasesWithoutClearingIndicator() throws {
        var profile = try layout([focus])
        profile.globalHoldEnabled = true
        profile.turboEnabled = true
        var e = try ProfileInputEngine(profile: profile)
        for i in 0..<4 {
            let t = Double(i)
            try e.begin(contact: 1, control: focus.id, at: t)
            XCTAssertEqual(e.latchedControls.contains(focus.id), i % 2 == 0)
            XCTAssertEqual(e.state.buttons, [.leftStick, .rightStick])
            try e.end(contact: 1, at: t + 0.001)
            try e.tick(at: t + 0.149)
            XCTAssertEqual(e.state.buttons, [.leftStick, .rightStick])
            try e.tick(at: t + 0.150)
            XCTAssertTrue(e.state.isNeutral)
            XCTAssertNil(e.nextDeadline)
            XCTAssertEqual(e.latchedControls.contains(focus.id), i % 2 == 0)
        }
    }

    func testFastOffTapWaitsForActualReleaseAndCannotVanishOnALateTimer() throws {
        var e = try ProfileInputEngine(profile: layout([focus]))
        try e.activate(focus.id, at: 0)
        try e.activate(focus.id, at: 0.02)
        XCTAssertTrue(e.latchedControls.isEmpty)
        XCTAssertEqual(e.state.buttons, [.leftStick, .rightStick])
        try e.tick(at: 0.5)
        XCTAssertTrue(e.state.isNeutral)
        XCTAssertEqual(try XCTUnwrap(e.nextDeadline), 0.6, accuracy: 1e-9)
        try e.tick(at: 0.599)
        XCTAssertTrue(e.state.isNeutral)
        try e.tick(at: 0.6)
        XCTAssertEqual(e.state.buttons, [.leftStick, .rightStick])
        try e.tick(at: 0.75)
        XCTAssertTrue(e.state.isNeutral)
        XCTAssertNil(e.nextDeadline)
    }

    func testHeldFingerAndSecondFingerCannotRepeatFocus() throws {
        var e = try ProfileInputEngine(profile: layout([focus]))
        try e.begin(contact: 1, control: focus.id, at: 0)
        try e.begin(contact: 2, control: focus.id, at: 0.02)
        try e.end(contact: 1, at: 0.05)
        try e.tick(at: 0.15)
        XCTAssertTrue(e.state.isNeutral)
        XCTAssertNil(e.nextDeadline)
        try e.end(contact: 2, at: 2)
        XCTAssertEqual(e.latchedControls, [focus.id])
        XCTAssertTrue(e.state.isNeutral)
    }

    func testIndependentHoldsAreRestoredAfterEachCombinedClick() throws {
        var e = try ProfileInputEngine(profile: layout([focus, run, click]))
        try e.activate(run.id, at: 0)
        for i in 1...2 {
            let t = Double(i)
            try e.activate(focus.id, at: t)
            XCTAssertTrue(e.state.isNeutral)
            XCTAssertTrue(e.latchedControls.contains(run.id))
            try e.tick(at: t + 0.1)
            XCTAssertEqual(e.state.buttons, [.leftStick, .rightStick])
            try e.tick(at: t + 0.25)
            XCTAssertEqual(e.state.buttons, [.leftStick])
        }
        try e.activate(click.id, at: 3)
        XCTAssertEqual(e.latchedControls, [run.id, click.id])
        XCTAssertEqual(e.state.buttons, [.leftStick, .rightStick])
    }

    func testStopAndScopedCancelDoNotFirePendingClick() throws {
        for scoped in [true, false] {
            var e = try ProfileInputEngine(profile: layout([focus]))
            try e.activate(focus.id, at: 0)
            try e.activate(focus.id, at: 0.01)
            if scoped { e.releaseControls([focus.id]) } else { e.releaseAll() }
            XCTAssertTrue(e.state.isNeutral)
            XCTAssertNil(e.nextDeadline)
            try e.tick(at: 1)
            XCTAssertTrue(e.state.isNeutral)
            XCTAssertTrue(e.latchedControls.isEmpty)
        }
    }

    func testOnlyNamedStandaloneFocusIsSpecial() throws {
        var custom = focus
        custom.name = "Hold both"
        var e = try ProfileInputEngine(profile: layout([custom]))
        try e.activate(custom.id, at: 0)
        try e.tick(at: 1)
        XCTAssertEqual(e.state.buttons, [.leftStick, .rightStick])
        try e.apply(profile: layout([focus]))
        try e.activate(focus.id, at: 2)
        try e.tick(at: 2.15)
        XCTAssertTrue(e.state.isNeutral)
        XCTAssertTrue(ProfileControl(name: "Focus", payload: "X360RS,X360LS", tapToHoldEnabled: true).togglesStandaloneFocus)
        XCTAssertFalse(ProfileControl(name: "Focus", payload: "X360LS,X360RS").togglesStandaloneFocus)
        XCTAssertFalse(ProfileControl(name: "Focus", payload: "X360LS", tapToHoldEnabled: true).togglesStandaloneFocus)
        XCTAssertFalse(ProfileControl(name: "Focus", payload: "X360LS,X360RS,LT:1.0", tapToHoldEnabled: true).togglesStandaloneFocus)
    }
}

extension StandaloneFocusTests {
    func testFaceTapsStayIndependentOfStandaloneFocus() throws {
        for action in [ControllerControlID.a, .b, .x, .y] {
            var c = ProfileControl(actions: [action], buttonBehavior: .init(holdToggle: true, holdMilliseconds: 1000))
            c.repeatGesture = .tripleTap
            for liftFocus in [true, false] {
                var e = try ProfileInputEngine(profile: layout([focus, c]))
                try e.begin(contact: 1, control: focus.id, at: 0)
                if liftFocus { try e.end(contact: 1, at: 0.020) }
                let button = try XCTUnwrap(action.padButton)
                try e.begin(contact: 2, control: c.id, at: 0.050)
                XCTAssertEqual(e.state.buttons, [.leftStick, .rightStick, button])
                try e.tick(at: 0.150)
                XCTAssertEqual(e.state.buttons, [button])
                try e.end(contact: 2, at: 0.200)
                XCTAssertTrue(e.state.isNeutral)
                XCTAssertEqual(e.latchedControls, [focus.id])
                if !liftFocus { try e.end(contact: 1, at: 0.250) }
                try e.begin(contact: 3, control: c.id, at: 0.750)
                XCTAssertEqual(e.state.buttons, [button])
                try e.end(contact: 3, at: 0.820)
                XCTAssertEqual(e.latchedControls, [focus.id])
                XCTAssertTrue(e.state.isNeutral)
                try e.begin(contact: 4, control: focus.id, at: 1)
                XCTAssertEqual(e.state.buttons, [.leftStick, .rightStick])
                XCTAssertTrue(e.latchedControls.isEmpty)
                try e.end(contact: 4, at: 1.050)
                try e.tick(at: 1.150)
                XCTAssertTrue(e.state.isNeutral)
            }
        }
    }
}
