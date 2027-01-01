import XCTest
@testable import ControllerCore

final class ImmediateTriggerAimTests: XCTestCase {
    private let focus = "LT:1.0,X360RS,X360LS"
    private let scope = "LT:1.0,X360RS(D200)(U200)"

    private func aim(_ payload: String, hold: Int = 1000, latch: Bool = true,
                     center: Bool = true, output: ButtonAimOutput = .rightStick) -> ProfileControl {
        ProfileControl(name: "Aim", buttonBehavior: .init(holdMilliseconds: hold),
                       payload: payload, buttonAim: .init(enabled: true, tuning: .init(
                        output: output, fullDisplacement: 24, deadzone: 2, autoCenter: center)),
                       holdToLatchAimEnabled: latch)
    }

    private func profile(_ controls: [ProfileControl]) throws -> ControllerProfile {
        let placements = controls.map { ProfilePlacement(id: $0.id, position: .init(x: 0.5, y: 0.5)) }
        return try ControllerProfile(controls: controls, portrait: placements, landscape: placements)
    }

    private func engine(_ controls: ProfileControl...) throws -> ProfileInputEngine {
        try ProfileInputEngine(profile: profile(controls), startTriggerAimOnTouch: true)
    }

    private func sample(_ dx: Double = 0, _ dy: Double = 0) -> ButtonPointerSample {
        .init(x: 22 + dx, y: 22 + dy, width: 44, height: 44)
    }

    private func begin(_ e: inout ProfileInputEngine, _ c: ProfileControl, _ time: Double) throws {
        try e.beginButton(contact: 1, control: c.id, sample: sample(), at: time)
    }

    private func tap(_ e: inout ProfileInputEngine, _ c: ProfileControl, _ time: Double) throws {
        try begin(&e, c, time)
        try e.endButton(contact: 1, finalSamples: [sample()], at: time + 0.05)
    }

    func testQuickAimUsesSavedStrengthAndFollowsFingerBeforeAnyLatch() throws {
        let c = aim("LT:0.6", hold: 500)
        var e = try engine(c)
        try begin(&e, c, 0)
        XCTAssertEqual(e.practiceState.leftTrigger, 0.6)
        XCTAssertEqual(e.state.buttons, [.leftTrigger])
        XCTAssertTrue(e.outputControls.contains(c.id))
        XCTAssertFalse(e.latchedControls.contains(c.id))
        try e.moveButtonBatch(contact: 1, samples: [sample(0, -13)], at: 0.02)
        XCTAssertEqual(e.state.rightStick.y, 0.5, accuracy: 1e-8)
        try e.moveButtonBatch(contact: 1, samples: [sample(-36)], at: 0.1)
        XCTAssertEqual(e.state.rightStick.x, -1, accuracy: 1e-8)
        XCTAssertEqual(e.practiceState.leftTrigger, 0.6)
        try e.endButton(contact: 1, finalSamples: [sample(-42)], at: 0.499)
        XCTAssertEqual(e.practiceState, .neutral)
        try e.tick(at: 1)
        XCTAssertTrue(e.latchedControls.isEmpty)
        XCTAssertNil(e.nextDeadline)
    }

    func testFocusDelaysBothStickClicksUntilItsFullHold() throws {
        let c = aim(focus)
        var e = try engine(c)
        try begin(&e, c, 0)
        try e.moveButtonBatch(contact: 1, samples: [sample(13)], at: 0.03)
        try e.tick(at: 0.999)
        XCTAssertEqual(e.state.buttons, [.leftTrigger])
        XCTAssertEqual(e.state.rightStick.x, 0.5, accuracy: 1e-8)
        try e.tick(at: 1)
        XCTAssertEqual(e.state.buttons, [.leftTrigger, .leftStick, .rightStick])
        XCTAssertEqual(e.state.rightStick.x, 0.5, accuracy: 1e-8)
        try e.end(contact: 1, at: 1.01)
        XCTAssertEqual(e.state.rightStick, .zero)
        XCTAssertEqual(e.state.buttons, [.leftTrigger, .leftStick, .rightStick])
        XCTAssertTrue(e.latchedControls.contains(c.id))
    }

    func testShortFocusAndScopeNeverStartClicksEvenAfterRepeatedHolds() throws {
        for c in [aim(focus), aim(scope)] {
            var e = try engine(c)
            for start in [0.0, 1.05, 2.1] {
                try begin(&e, c, start)
                try e.moveButtonBatch(contact: 1, samples: [sample(5)], at: start + 0.05)
                XCTAssertGreaterThan(e.state.rightStick.x, 0)
                try e.tick(at: start + 0.99)
                XCTAssertEqual(e.state.buttons, [.leftTrigger])
                try e.end(contact: 1, at: start + 0.999)
                XCTAssertEqual(e.practiceState, .neutral)
                XCTAssertNil(e.nextDeadline)
            }
            try e.tick(at: 10)
            XCTAssertEqual(e.practiceState, .neutral)
        }
    }

    func testScopeClickMeasuredFromLatchEvenIfLiftAndRetouchBracketIt() throws {
        let c = aim(scope)
        var e = try engine(c)
        try begin(&e, c, 0)
        XCTAssertEqual(e.state.buttons, [.leftTrigger])
        try e.tick(at: 0.2)
        XCTAssertEqual(e.state.buttons, [.leftTrigger])
        try e.end(contact: 1, at: 1)
        XCTAssertTrue(e.latchedControls.contains(c.id))
        XCTAssertEqual(try XCTUnwrap(e.nextDeadline), 1.2, accuracy: 1e-8)
        try begin(&e, c, 1.1)
        try e.moveButtonBatch(contact: 1, samples: [sample(0, 24)], at: 1.15)
        for (time, click) in [(1.199, false), (1.2, true), (1.399, true), (1.4, false)] {
            try e.tick(at: time)
            XCTAssertEqual(e.state.buttons.contains(.rightStick), click)
            XCTAssertEqual(e.practiceState.leftTrigger, 1)
            XCTAssertEqual(e.state.rightStick.y, -1, accuracy: 1e-8)
        }
        try e.end(contact: 1, at: 1.5)
        XCTAssertNil(e.nextDeadline)
        XCTAssertEqual(e.state.buttons, [.leftTrigger])
        XCTAssertEqual(e.state.rightStick, .zero)
    }

    func testQuickAimCorrectionsAreNotDoubleTapsButStationaryTapsRelease() throws {
        for c in [aim("LT:1.0", hold: 500), aim(focus), aim(scope)] {
            var e = try engine(c)
            try begin(&e, c, 0)
            try e.tick(at: 1)
            try e.end(contact: 1, at: 1.5)
            for start in [2.0, 2.15] {
                try begin(&e, c, start)
                try e.moveButtonBatch(contact: 1, samples: [sample(8)], at: start + 0.03)
                XCTAssertGreaterThan(e.state.rightStick.x, 0.25)
                try e.endButton(contact: 1, finalSamples: [sample()], at: start + 0.08)
                XCTAssertTrue(e.latchedControls.contains(c.id))
                XCTAssertEqual(e.practiceState.leftTrigger, 1)
            }
            // A coalesced out-and-back correction on lift must also break a pending tap.
            try tap(&e, c, 2.32)
            try begin(&e, c, 2.48)
            try e.endButton(contact: 1, finalSamples: [sample(0, 8), sample()], at: 2.55)
            XCTAssertTrue(e.latchedControls.contains(c.id))
            try tap(&e, c, 2.65)
            XCTAssertTrue(e.latchedControls.contains(c.id))
            try tap(&e, c, 2.8)
            XCTAssertEqual(e.practiceState, .neutral)
            XCTAssertTrue(e.latchedControls.isEmpty)
        }
    }

    func testFineMotionBeforeLatchTakesOverRetainedStickAndRespectsAutoCenterOff() throws {
        let c = aim("LT:1.0", hold: 500, center: false)
        let stick = ProfileControl(kind: .rightStick, stickBehavior: .init(autoCenter: false))
        var e = try engine(c, stick)
        try e.begin(contact: 2, control: stick.id, position: .init(x: -0.75), at: 0)
        try e.end(contact: 2, at: 0.1)
        XCTAssertEqual(e.state.rightStick.x, -0.75, accuracy: 1e-8)
        try begin(&e, c, 0.2)
        XCTAssertEqual(e.practiceState.leftTrigger, 1)
        try e.moveButtonBatch(contact: 1, samples: [sample(5)], at: 0.25)
        XCTAssertNil(e.retainedSticks[stick.id])
        XCTAssertEqual(e.state.rightStick.x, 3.0 / 22, accuracy: 1e-8)
        try e.tick(at: 0.7)
        XCTAssertTrue(e.latchedControls.contains(c.id))
        try e.end(contact: 1, at: 0.75)
        XCTAssertEqual(e.state.rightStick.x, 3.0 / 22, accuracy: 1e-8)
        try tap(&e, c, 1)
        try tap(&e, c, 1.2)
        XCTAssertEqual(e.state, .neutral)
    }

    func testLiveAutoCenterSwitchRespectsFivePointDragBeforeLatch() throws {
        let c = aim(focus)
        let disable = ProfileControl(payload: "AUTO_CENTER_OFF")
        let enable = ProfileControl(payload: "AUTO_CENTER_ON")
        var e = try engine(c, disable, enable)
        try e.activate(disable.id, at: 0)
        try begin(&e, c, 0.1)
        try e.moveButtonBatch(contact: 1, samples: [sample(0, -5)], at: 0.15)
        XCTAssertEqual(e.state.rightStick.y, 3.0 / 22, accuracy: 1e-8)
        try e.tick(at: 1.1)
        try e.end(contact: 1, at: 1.2)
        XCTAssertEqual(e.state.rightStick.y, 3.0 / 22, accuracy: 1e-8)
        XCTAssertEqual(e.state.buttons, [.leftTrigger, .leftStick, .rightStick])
        try e.activate(enable.id, at: 1.4)
        XCTAssertEqual(e.state.rightStick, .zero)
        XCTAssertEqual(e.state.buttons, [.leftTrigger])
        XCTAssertTrue(e.latchedControls.contains(c.id))
    }

    func testBothFireModesTrackWithoutLatchingOrChangingTheirCadence() throws {
        for repeated in [true, false] {
            let c = aim(repeated ? "LT:0.5,RT:0.7(R100)(U50)" : "LT:0.5,RT:0.7", latch: false)
            var e = try engine(c)
            try begin(&e, c, 0)
            XCTAssertEqual(e.practiceState.leftTrigger, 0.5)
            XCTAssertEqual(e.practiceState.rightTrigger, 0.7)
            try e.moveButtonBatch(contact: 1, samples: [sample(13)], at: 0.05)
            XCTAssertEqual(e.practiceState.rightTrigger, repeated ? 0 : 0.7)
            XCTAssertEqual(e.state.rightStick.x, 0.5, accuracy: 1e-8)
            try e.tick(at: 0.1)
            XCTAssertEqual(e.practiceState.rightTrigger, 0.7)
            XCTAssertEqual(e.practiceState.leftTrigger, 0.5)
            try e.end(contact: 1, at: 0.12)
            XCTAssertEqual(e.practiceState, .neutral)
            try e.tick(at: 1)
            XCTAssertEqual(e.practiceState, .neutral)
        }
    }

    func testFireWithActiveRightStickPreservesTheOtherFingerUntilItLifts() throws {
        let c = aim("LT:0.5,RT:0.7", latch: false)
        let stick = ProfileControl(kind: .rightStick)
        var e = try engine(c, stick)
        try e.begin(contact: 2, control: stick.id, position: .init(x: -0.75), at: 0)
        try begin(&e, c, 0.1)
        XCTAssertEqual(e.capturedControl(for: 1), c.id)
        XCTAssertEqual(e.practiceState.leftTrigger, 0.5)
        XCTAssertEqual(e.practiceState.rightTrigger, 0.7)
        try e.moveButtonBatch(contact: 1, samples: [sample(13)], at: 0.15)
        XCTAssertEqual(e.state.rightStick.x, -0.75, accuracy: 1e-8)
        try e.end(contact: 2, at: 0.2)
        try e.moveButtonBatch(contact: 1, samples: [sample(5)], at: 0.21)
        XCTAssertEqual(e.state.rightStick.x, 3.0 / 22, accuracy: 1e-8)
        try e.end(contact: 1, at: 0.3)
        XCTAssertEqual(e.practiceState, .neutral)
    }

    func testExplicitDelayOnLeftTriggerIsNeverBypassed() throws {
        let c = aim("LT:0.6(D300)", latch: false)
        var e = try engine(c)
        try begin(&e, c, 0)
        try e.tick(at: 0.299)
        XCTAssertEqual(e.practiceState.leftTrigger, 0)
        try e.tick(at: 0.3)
        XCTAssertEqual(e.practiceState.leftTrigger, 0.6)
        try e.end(contact: 1, at: 0.4)
        XCTAssertEqual(e.practiceState, .neutral)
    }

    func testCancellationBeforeAndAfterScopeLatchLeavesNoTriggerMotionOrClick() throws {
        let c = aim(scope)
        var p = try profile([c])
        try p.addPage(name: "Drive")
        for time in [0.25, 1.1, 1.3] {
            for action in 0...4 {
                var e = try ProfileInputEngine(profile: p, startTriggerAimOnTouch: true)
                try begin(&e, c, 0)
                try e.moveButtonBatch(contact: 1, samples: [sample(10)], at: 0.1)
                if time >= 1 { try e.tick(at: 1) }
                try e.tick(at: time)
                XCTAssertEqual(e.practiceState.leftTrigger, 1)
                XCTAssertEqual(e.state.buttons.contains(.rightStick), time == 1.3)
                switch action {
                case 0: try e.cancel(contact: 1, at: time)
                case 1: e.releaseControls([c.id])
                case 2: e.releaseAll()
                case 3: _ = try e.selectPage(p.pages[1].id, at: time)
                default: try e.apply(profile: p)
                }
                XCTAssertEqual(e.practiceState, .neutral)
                XCTAssertTrue(e.latchedControls.isEmpty)
                XCTAssertNil(e.nextDeadline)
                try e.tick(at: 10)
                XCTAssertEqual(e.practiceState, .neutral)
            }
        }
    }

    func testReapplyingProfileRetainsOptInButClearsTheOldTouch() throws {
        let c = aim(focus)
        let p = try profile([c])
        var e = try engine(c)
        try begin(&e, c, 0)
        try e.apply(profile: p)
        XCTAssertEqual(e.practiceState, .neutral)
        try begin(&e, c, 2)
        XCTAssertEqual(e.state.buttons, [.leftTrigger])
        XCTAssertFalse(e.latchedControls.contains(c.id))
    }

    func testEarlyAimReleaseLeavesOtherTriggerAndButtonOwnersIntact() throws {
        let c = aim("LT:0.8,X360LS")
        let other = ProfileControl(payload: "LT:0.4,X360A")
        var e = try engine(c, other)
        try e.begin(contact: 2, control: other.id, at: 0)
        try begin(&e, c, 0.1)
        XCTAssertEqual(e.practiceState.leftTrigger, 0.8)
        XCTAssertEqual(e.state.buttons, [.leftTrigger, .a])
        try e.end(contact: 1, at: 0.2)
        XCTAssertEqual(e.state.buttons, [.leftTrigger, .a])
        XCTAssertEqual(e.practiceState.leftTrigger, 0.4)
        try e.end(contact: 2, at: 0.3)
        XCTAssertEqual(e.practiceState, .neutral)
    }

    func testOtherOutputsAndDefaultEngineKeepOriginalHoldTiming() throws {
        for c in [aim(focus, output: .leftStick), aim(focus, output: .mouse),
                  aim("RT:1.0,X360A"), aim("X360LS,X360RS")] {
            var e = try engine(c)
            try begin(&e, c, 0)
            try e.moveButtonBatch(contact: 1, samples: [sample(8)], at: 0.2)
            XCTAssertEqual(e.practiceState, .neutral, c.payload ?? "")
        }
        let c = aim(focus)
        var e = try ProfileInputEngine(profile: profile([c]))
        try begin(&e, c, 0)
        try e.moveButtonBatch(contact: 1, samples: [sample(13)], at: 0.5)
        XCTAssertEqual(e.practiceState, .neutral)
        try e.tick(at: 1)
        XCTAssertEqual(e.state.buttons, [.leftTrigger, .leftStick, .rightStick])
        XCTAssertEqual(e.state.rightStick.x, 0.5, accuracy: 1e-8)
    }
}

extension ImmediateTriggerAimTests {
    func testAimBoostPreservesNeutralDirectionAndOuterCurve() {
        for boost in 0...20 {
            XCTAssertEqual(StickPosition.zero.boostingAimStart(boost), .zero)
            var previous = 0.0
            for step in 1...1024 {
                let x = Double(step)/1024
                let input = StickPosition(x: -0.6*x, y: 0.8*x)
                let output = input.boostingAimStart(boost)
                if boost == 0 || x >= 0.40 { XCTAssertEqual(input, output) }
                let magnitude = hypot(output.x, output.y)
                XCTAssertGreaterThan(magnitude, previous)
                XCTAssertEqual(output.x, -0.6*magnitude, accuracy: 1e-13)
                XCTAssertEqual(output.y,  0.8*magnitude, accuracy: 1e-13)
                previous = magnitude
            }
        }
    }

    func testAimBoostRespectsProfileAndOnlyChangesDirectRightStickAim() throws {
        for (payload, channel) in [("LT:1.0", ButtonAimOutput.rightStick),
                                   ("LT:1.0", .leftStick), ("X360LB", .rightStick)] {
            let button = aim(payload, latch: false, output: channel)
            var e = try engine(button)
            XCTAssertEqual(e.aimStartBoostPercent, 0)
            e.setAimStartBoost(22)
            XCTAssertEqual(e.aimStartBoostPercent, 20)
            e.setAimStartBoost(12)
            try begin(&e, button, 0)
            try e.moveButtonBatch(contact: 1, samples: [sample(2)], at: 0.001)
            XCTAssertEqual(e.state.rightStick, .zero)
            XCTAssertEqual(e.state.leftStick, .zero)
            try e.moveButtonBatch(contact: 1, samples: [sample(4.2)], at: 0.002)
            let expected: Double = channel == .rightStick && payload.hasPrefix("LT") ? 0.1675 : 0.1
            for t in [0.003, 0.01, 0.1, 0.2] {
                try e.tick(at: t)
                let out = channel == .rightStick ? e.state.rightStick : e.state.leftStick
                XCTAssertEqual(out.x, expected, accuracy: 1e-10)
                XCTAssertEqual(e.stickPositions[button.id], out)
                XCTAssertEqual(e.practiceState.gamepad.rightStick, e.state.rightStick)
            }
            try e.endButton(contact: 1, finalSamples: [], at: 0.3)
            XCTAssertTrue(e.state.isNeutral)
            try e.apply(profile: e.profile)
            XCTAssertEqual(e.aimStartBoostPercent, 12)
            try e.apply(profile: profile([button]))
            XCTAssertEqual(e.aimStartBoostPercent, 0)
        }
    }
}
