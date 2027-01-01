import Foundation
import XCTest
@testable import ControllerCore

final class HoldToLatchAimPulseTests: XCTestCase {
    private func control(_ payload: String = "LT:1.0,X360RS(D200)(U200)") -> ProfileControl {
        .init(name: "Aim + Scope", buttonBehavior: .init(holdMilliseconds: 1000),
              payload: payload, buttonAim: .init(enabled: true,
              tuning: .init(output: .rightStick, fullDisplacement: 100, deadzone: 0)),
              holdToLatchAimEnabled: true)
    }
    private func profile(_ controls: [ProfileControl], turbo: Bool = false) throws -> ControllerProfile {
        let placements = controls.map { ProfilePlacement(id: $0.id, position: .init(x: 0.5, y: 0.5)) }
        return try .init(controls: controls, portrait: placements, landscape: placements, turboEnabled: turbo)
    }
    private func point(_ x: Double = 50) -> ButtonPointerSample {
        .init(x: x, y: 50, width: 100, height: 100)
    }
    private func begin(_ engine: inout ProfileInputEngine, _ c: ProfileControl, _ time: Double) throws {
        try engine.beginButton(contact: 1, control: c.id, sample: point(), at: time)
    }
    private func tap(_ engine: inout ProfileInputEngine, _ c: ProfileControl, _ time: Double) throws {
        try begin(&engine, c, time)
        try engine.end(contact: 1, at: time + 0.02)
    }
    private func assertScope(_ engine: ProfileInputEngine, held: Bool = true, click: Bool,
                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(engine.practiceState.leftTrigger, held ? 1 : 0, file: file, line: line)
        XCTAssertEqual(engine.state.buttons.contains(.rightStick), click, file: file, line: line)
    }

    func testValidationAcceptsHeldOutputsWithBoundedDigitalClicksOnly() throws {
        for payload in ["LT:1.0,X360RS(U200)", "LT:1.0,X360RS(D200)(U200)",
                        "W,X360RS(U200)", "MOUSE_LEFT_DOWN,X360A(D0)(U1)",
                        "LT:1.0,X360RS,X360LS"] {
            let program = try ControllerPayloadProgram.parse(payload)
            XCTAssertNoThrow(try HoldToLatchAimPayload.validate(program), payload)
            XCTAssertNoThrow(try control(payload).validate(), payload)
            XCTAssertEqual(HoldToLatchAimPayload.usesTimedActivation(program), payload.contains("("))
        }
        for payload in ["", "X360RS(U200)", "LT:1.0,X360RS(D200)",
                        "LT:1.0,X360RS(I)(U200)", "LT:1.0,X360RS(SOR)(U200)",
                        "LT:1.0,X360RS(R500)(U200)", "LT:1.0,X360RS(HRD100)(U200)",
                        "LT:1.0,RT:1(U200)", "LT:1.0,RT:1P0.2", "LT:1.0,W(U200)",
                        "LT:1.0,MOUSE_LEFT_DOWN(U200)", "LT:1.0,RS:R50(U200)",
                        "LT:1.0,WAIT_100,X360RS(U200)", "LT:0,X360RS(U200)",
                        "LT:1.0,X360RS,X360RS(U200)"] {
            XCTAssertThrowsError(try control(payload).validate(), payload)
        }
    }

    func testActivationHoldsAimThenClicksForExactlyTwoHundredMilliseconds() throws {
        let c = control()
        var engine = try ProfileInputEngine(profile: profile([c]))
        try begin(&engine, c, 0)
        try engine.moveButtonBatch(contact: 1, samples: [point(90)], at: 0.5)
        try engine.tick(at: 0.999)
        XCTAssertEqual(engine.practiceState, .neutral)
        try engine.tick(at: 1)
        assertScope(engine, click: false)
        XCTAssertEqual(engine.state.rightStick.x, 0.4, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(engine.nextDeadline), 1.2, accuracy: 1e-12)
        try engine.tick(at: 1.199)
        assertScope(engine, click: false)
        try engine.tick(at: 1.2)
        assertScope(engine, click: true)
        XCTAssertEqual(try XCTUnwrap(engine.nextDeadline), 1.4, accuracy: 1e-12)
        try engine.tick(at: 1.399)
        assertScope(engine, click: true)
        try engine.tick(at: 1.4)
        assertScope(engine, click: false)
        try engine.end(contact: 1, at: 1.45)
        XCTAssertEqual(engine.state.rightStick, .zero)
        try engine.tick(at: 5)
        assertScope(engine, click: false)
        XCTAssertTrue(engine.latchedControls.contains(c.id))
        XCTAssertNil(engine.nextDeadline)
    }

    func testLiftAndRetouchBeforeClickPreserveTheOriginalSchedule() throws {
        let c = control()
        var engine = try ProfileInputEngine(profile: profile([c]))
        try begin(&engine, c, 0)
        try engine.end(contact: 1, at: 1)
        assertScope(engine, click: false)
        try begin(&engine, c, 1.05)
        try engine.moveButtonBatch(contact: 1, samples: [point(90)], at: 1.1)
        XCTAssertEqual(try XCTUnwrap(engine.nextDeadline), 1.2, accuracy: 1e-12)
        try engine.tick(at: 1.2)
        assertScope(engine, click: true)
        try engine.end(contact: 1, at: 1.25)
        assertScope(engine, click: true)
        try engine.tick(at: 1.4)
        assertScope(engine, click: false)
    }

    func testRetouchDragAndSingleTapDoNotRestartCompletedClick() throws {
        let c = control()
        var engine = try ProfileInputEngine(profile: profile([c]))
        try begin(&engine, c, 0)
        try engine.tick(at: 1)
        try engine.tick(at: 1.2)
        try engine.end(contact: 1, at: 1.5)
        try begin(&engine, c, 2)
        try engine.moveButtonBatch(contact: 1, samples: [point(90)], at: 2.1)
        XCTAssertEqual(engine.state.rightStick.x, 0.4, accuracy: 1e-12)
        assertScope(engine, click: false)
        try engine.tick(at: 2.2)
        assertScope(engine, click: false)
        try engine.end(contact: 1, at: 2.3)
        XCTAssertEqual(engine.state.rightStick, .zero)
        try tap(&engine, c, 3)
        try engine.tick(at: 3.2)
        assertScope(engine, click: false)
        XCTAssertNil(engine.nextDeadline)
    }

    func testDoubleTapCancelsPendingClickAndReholdStartsOnlyOneNewClick() throws {
        let c = control()
        var engine = try ProfileInputEngine(profile: profile([c]))
        try begin(&engine, c, 0)
        try engine.end(contact: 1, at: 1)
        try tap(&engine, c, 1.01)
        try tap(&engine, c, 1.06)
        XCTAssertEqual(engine.practiceState, .neutral)
        XCTAssertFalse(engine.latchedControls.contains(c.id))
        try engine.tick(at: 1.5)
        XCTAssertEqual(engine.practiceState, .neutral)
        XCTAssertNil(engine.nextDeadline)
        try begin(&engine, c, 2)
        try engine.tick(at: 3)
        assertScope(engine, click: false)
        try engine.tick(at: 3.2)
        assertScope(engine, click: true)
        try engine.tick(at: 3.4)
        assertScope(engine, click: false)
    }

    func testStopAllAndCancellationErasePendingAndActiveClicks() throws {
        for stopTime in [1.1, 1.3] {
            for cancelContact in [false, true] {
                let c = control()
                var engine = try ProfileInputEngine(profile: profile([c]))
                try begin(&engine, c, 0)
                try engine.tick(at: 1)
                if stopTime > 1.2 { try engine.tick(at: 1.2) }
                try engine.tick(at: stopTime)
                if cancelContact { try engine.cancel(contact: 1, at: stopTime) }
                else { engine.releaseAll() }
                XCTAssertEqual(engine.practiceState, .neutral)
                try engine.tick(at: 10)
                XCTAssertEqual(engine.practiceState, .neutral)
                XCTAssertTrue(engine.latchedControls.isEmpty)
                XCTAssertNil(engine.nextDeadline)
            }
        }
    }

    func testLateHoldAndClickTimersPreserveAFullObservedClickWindow() throws {
        for start in [0.0, 10_000_000.0] {
            let c = control()
            var engine = try ProfileInputEngine(profile: profile([c]))
            try begin(&engine, c, start)
            try engine.tick(at: start + 2)
            assertScope(engine, click: false)
            XCTAssertEqual(try XCTUnwrap(engine.nextDeadline), start + 2.2, accuracy: 1e-8)
            try engine.tick(at: start + 3)
            assertScope(engine, click: true)
            XCTAssertEqual(try XCTUnwrap(engine.nextDeadline), start + 3.2, accuracy: 1e-8)
            try engine.tick(at: start + 3.199)
            assertScope(engine, click: true)
            try engine.tick(at: start + 3.2)
            assertScope(engine, click: false)
        }
        let c = control("LT:1.0,X360RS(U200)")
        var engine = try ProfileInputEngine(profile: profile([c]))
        try begin(&engine, c, 0)
        try engine.tick(at: 2)
        assertScope(engine, click: true)
        XCTAssertEqual(try XCTUnwrap(engine.nextDeadline), 2.2, accuracy: 1e-12)
        try engine.tick(at: 2.2)
        assertScope(engine, click: false)
    }

    func testGlobalTurboNeverRepeatsScopeClickOrInterruptsHeldAim() throws {
        let c = control()
        var engine = try ProfileInputEngine(profile: profile([c], turbo: true))
        try begin(&engine, c, 0)
        try engine.tick(at: 1)
        for index in 1...100 {
            let time = 1 + Double(index) / 100
            try engine.tick(at: time)
            assertScope(engine, click: time >= 1.2 && time < 1.4)
        }
        XCTAssertNil(engine.nextDeadline)
    }

    func testScopePulseAndOffPreserveOtherOwnersOfSameOutputs() throws {
        let c = control(), other = ProfileControl(payload: "LT:0.4,X360RS")
        var engine = try ProfileInputEngine(profile: profile([c, other]))
        try engine.begin(contact: 2, control: other.id, at: 0)
        try begin(&engine, c, 0)
        try engine.tick(at: 1)
        try engine.tick(at: 1.2)
        try engine.end(contact: 1, at: 1.5)
        assertScope(engine, click: true)
        try tap(&engine, c, 2)
        try tap(&engine, c, 2.1)
        XCTAssertEqual(engine.practiceState.leftTrigger, 0.4)
        XCTAssertTrue(engine.state.buttons.contains(.rightStick))
        try engine.end(contact: 2, at: 2.5)
        XCTAssertEqual(engine.practiceState, .neutral)
    }

    func testSeparateDpadWorksAfterLiftWhileAimStaysLatched() throws {
        let c = control(), up = ProfileControl(actions: [.dpadUp]), down = ProfileControl(actions: [.dpadDown])
        var engine = try ProfileInputEngine(profile: profile([c, up, down]))
        try begin(&engine, c, 0)
        try engine.end(contact: 1, at: 1)
        try engine.tick(at: 1.2)
        try engine.tick(at: 1.4)
        for (offset, button) in [up, down].enumerated() {
            let time = 2 + Double(offset)
            try engine.begin(contact: 1, control: button.id, at: time)
            XCTAssertEqual(engine.state.dpad, offset == 0 ? .up : .down)
            assertScope(engine, click: false)
            try engine.end(contact: 1, at: time + 0.1)
            assertScope(engine, click: false)
        }
    }

    func testAccessibilityActivationOwnsOneClickAndOffCancelsIt() throws {
        let c = control()
        var engine = try ProfileInputEngine(profile: profile([c]))
        try engine.activate(c.id, at: 0)
        assertScope(engine, click: false)
        try engine.tick(at: 0.2)
        assertScope(engine, click: true)
        try engine.tick(at: 0.4)
        assertScope(engine, click: false)
        try engine.activate(c.id, at: 0.5)
        XCTAssertEqual(engine.practiceState, .neutral)
        try engine.activate(c.id, at: 1)
        try engine.activate(c.id, at: 1.1)
        try engine.tick(at: 2)
        XCTAssertEqual(engine.practiceState, .neutral)
        XCTAssertNil(engine.nextDeadline)
    }

    func testExistingPlainFocusPayloadRemainsHeldWithOriginalLease() throws {
        let c = control("LT:1.0,X360RS,X360LS")
        var runtime = ButtonGestureRuntime(profile: try profile([c], turbo: true))
        XCTAssertTrue(runtime.begin(contact: 1, id: c.id, sample: point(), time: 0, occupied: [], retained: []))
        runtime.advance(to: 1)
        let lease = try XCTUnwrap(runtime.sessions[c.id]?.leases[.base]?.activationID)
        runtime.end(contact: 1, time: 1.1, cancelled: false)
        XCTAssertTrue(runtime.begin(contact: 2, id: c.id, sample: point(), time: 2, occupied: [], retained: []))
        runtime.advance(to: 5)
        XCTAssertEqual(runtime.sessions[c.id]?.leases[.base]?.activationID, lease)
        XCTAssertEqual(runtime.claims(at: 5).pressure[.left], 1)
        XCTAssertTrue(runtime.claims(at: 5).actions.isSuperset(of: [.leftStickClick, .rightStickClick]))
        XCTAssertNil(runtime.nextDeadline(after: 5))
    }
}
