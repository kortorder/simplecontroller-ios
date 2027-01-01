import Foundation
import XCTest
@testable import ControllerCore

final class HoldToLatchAimTests: XCTestCase {
    private func control(autoCenter: Bool = true, output: ButtonAimOutput = .rightStick) -> ProfileControl {
        .init(name: "Aim + Focus", buttonBehavior: .init(holdMilliseconds: 1000),
              payload: "LT:1.0,X360LS,X360RS", buttonAim: .init(enabled: true,
              tuning: .init(output: output, fullDisplacement: 100, deadzone: 0, autoCenter: autoCenter)),
              holdToLatchAimEnabled: true)
    }
    private func profile(_ controls: [ProfileControl], turbo: Bool = false) throws -> ControllerProfile {
        let placements = controls.map { ProfilePlacement(id: $0.id, position: .init(x: 0.5, y: 0.5)) }
        return try .init(controls: controls, portrait: placements, landscape: placements, turboEnabled: turbo)
    }
    private func point(_ x: Double = 50, _ y: Double = 50) -> ButtonPointerSample {
        .init(x: x, y: y, width: 100, height: 100)
    }
    private func begin(_ engine: inout ProfileInputEngine, _ control: ProfileControl, _ time: Double) throws {
        try engine.beginButton(contact: 1, control: control.id, sample: point(), at: time)
    }
    private func latch(_ engine: inout ProfileInputEngine, _ control: ProfileControl, _ time: Double = 0) throws {
        try begin(&engine, control, time)
        try engine.tick(at: time + 1)
        try engine.end(contact: 1, at: time + 1.01)
    }
    private func tap(_ engine: inout ProfileInputEngine, _ control: ProfileControl, _ time: Double) throws {
        try begin(&engine, control, time)
        try engine.end(contact: 1, at: time + 0.05)
    }
    private func assertHeld(_ engine: ProfileInputEngine, _ control: ProfileControl, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(engine.latchedControls.contains(control.id), file: file, line: line)
        XCTAssertEqual(engine.practiceState.leftTrigger, 1, file: file, line: line)
        XCTAssertTrue(engine.state.buttons.isSuperset(of: [.leftStick, .rightStick]), file: file, line: line)
    }
    func testExactHoldThresholdProducesNothingEarlyAndPersistsAfterLift() throws {
        let c = control()
        var engine = try ProfileInputEngine(profile: profile([c]))
        try begin(&engine, c, 0)
        XCTAssertEqual(engine.nextDeadline, 1)
        try engine.moveButtonBatch(contact: 1, samples: [point(90)], at: 0.5)
        try engine.tick(at: 0.999)
        XCTAssertEqual(engine.practiceState, .neutral)
        XCTAssertFalse(engine.latchedControls.contains(c.id))
        try engine.tick(at: 1)
        assertHeld(engine, c)
        XCTAssertEqual(engine.state.rightStick.x, 0.4, accuracy: 1e-12)
        try engine.end(contact: 1, at: 1.01)
        assertHeld(engine, c)
        XCTAssertEqual(engine.state.rightStick, .zero)
        try engine.tick(at: 5)
        assertHeld(engine, c)
        XCTAssertNil(engine.nextDeadline)
    }
    func testInterruptedHoldsNeverAccumulateAndNaturalThresholdLiftCanActivate() throws {
        let c = control()
        var engine = try ProfileInputEngine(profile: profile([c]))
        for time in [0.0, 1.0, 2.0] {
            try begin(&engine, c, time)
            try engine.end(contact: 1, at: time + 0.9)
            XCTAssertEqual(engine.practiceState, .neutral)
            XCTAssertFalse(engine.latchedControls.contains(c.id))
        }
        try begin(&engine, c, 3)
        try engine.end(contact: 1, at: 4)
        assertHeld(engine, c)
    }
    func testRetouchAndDragKeepTheSamePayloadLeaseWithoutPulsing() throws {
        let c = control()
        var runtime = ButtonGestureRuntime(profile: try profile([c]))
        XCTAssertTrue(runtime.begin(contact: 1, id: c.id, sample: point(), time: 0, occupied: [], retained: []))
        runtime.advance(to: 1)
        let lease = try XCTUnwrap(runtime.sessions[c.id]?.leases[.base]?.activationID)
        runtime.end(contact: 1, time: 1.01, cancelled: false)
        XCTAssertTrue(runtime.begin(contact: 2, id: c.id, sample: point(), time: 2, occupied: [], retained: []))
        _ = runtime.move(contact: 2, samples: [point(95)], time: 2.1, occupied: [])
        XCTAssertEqual(runtime.sessions[c.id]?.leases[.base]?.activationID, lease)
        XCTAssertEqual(runtime.claims(at: 2.1).pressure[.left], 1)
        XCTAssertEqual(runtime.analogs[c.id]?.position.x, 0.45)
        runtime.end(contact: 2, time: 2.2, cancelled: false)
        XCTAssertEqual(runtime.sessions[c.id]?.leases[.base]?.activationID, lease)
        XCTAssertNil(runtime.analogs[c.id])
    }
    func testFirstTapKeepsLatchSecondReleasesAndOffRequiresNewFullHold() throws {
        let c = control()
        var engine = try ProfileInputEngine(profile: profile([c]))
        try latch(&engine, c)
        try tap(&engine, c, 2)
        assertHeld(engine, c)
        try begin(&engine, c, 2.2)
        assertHeld(engine, c)
        try engine.end(contact: 1, at: 2.25)
        XCTAssertEqual(engine.practiceState, .neutral)
        XCTAssertTrue(engine.latchedControls.isEmpty)
        try tap(&engine, c, 2.4)
        try tap(&engine, c, 2.6)
        XCTAssertEqual(engine.practiceState, .neutral)
        try begin(&engine, c, 3)
        try engine.tick(at: 3.999)
        XCTAssertEqual(engine.practiceState, .neutral)
        try engine.tick(at: 4)
        assertHeld(engine, c)
    }
    func testExpiredTapWindowLongTouchAndOutAndBackDragDoNotRelease() throws {
        for scenario in 0...3 {
            let c = control()
            var engine = try ProfileInputEngine(profile: profile([c]))
            try latch(&engine, c)
            try tap(&engine, c, 2)
            try begin(&engine, c, scenario == 0 ? 2.401 : 2.2)
            if scenario == 2 {
                try engine.endButton(contact: 1, finalSamples: [point(80), point()], at: 2.25)
            } else if scenario == 3 {
                try engine.endButton(contact: 1, finalSamples: [point(-1), point()], at: 2.25)
            } else {
                try engine.end(contact: 1, at: scenario == 0 ? 2.45 : 2.451)
            }
            assertHeld(engine, c)
        }
    }
    func testTapThresholdEdgesAndDistantSecondTap() throws {
        let c = control()
        var engine = try ProfileInputEngine(profile: profile([c]))
        try latch(&engine, c)
        try begin(&engine, c, 2)
        try engine.end(contact: 1, at: 2.25)
        try begin(&engine, c, 2.6)
        try engine.end(contact: 1, at: 2.85)
        XCTAssertEqual(engine.practiceState, .neutral)
        try latch(&engine, c, 3)
        try tap(&engine, c, 5)
        try engine.beginButton(contact: 1, control: c.id, sample: point(90), at: 5.2)
        try engine.end(contact: 1, at: 5.25)
        assertHeld(engine, c)
    }
    func testAnalogLiftFollowsAutoCenterAndLiveOverrideButDoubleTapAlwaysClearsIt() throws {
        let c = control(autoCenter: false)
        let center = ProfileControl(payload: "AUTO_CENTER_ON")
        var engine = try ProfileInputEngine(profile: profile([c, center]))
        try begin(&engine, c, 0)
        try engine.tick(at: 1)
        try engine.moveButtonBatch(contact: 1, samples: [point(90)], at: 1.1)
        try engine.end(contact: 1, at: 1.2)
        XCTAssertEqual(engine.state.rightStick.x, 0.4, accuracy: 1e-12)
        assertHeld(engine, c)
        try engine.activate(center.id, at: 1.5)
        XCTAssertEqual(engine.state.rightStick, .zero)
        assertHeld(engine, c)
        try tap(&engine, c, 2)
        try tap(&engine, c, 2.2)
        XCTAssertEqual(engine.state, .neutral)
    }
    func testCancelReleaseControlsReleaseAllPageChangeAndProfileApplyClearEverything() throws {
        let c = control()
        for scenario in 0...5 {
            var p = try profile([c]); try p.addPage(name: "Other")
            var engine = try ProfileInputEngine(profile: p)
            if scenario == 0 {
                try begin(&engine, c, 0)
                try engine.cancel(contact: 1, at: 2)
            } else {
                try latch(&engine, c)
                try tap(&engine, c, 2)
                switch scenario {
                case 1: try begin(&engine, c, 2.2); try engine.cancel(contact: 1, at: 2.3)
                case 2: engine.releaseControls([c.id])
                case 3: engine.releaseAll()
                case 4: _ = try engine.selectPage(p.pages[1].id, at: 2.2)
                default: try engine.apply(profile: p)
                }
            }
            try engine.tick(at: 10)
            XCTAssertEqual(engine.state, .neutral)
            XCTAssertTrue(engine.latchedControls.isEmpty)
            XCTAssertNil(engine.nextDeadline)
        }
    }
    func testDoubleTapReleasesOnlyItsOwnPayloadClaims() throws {
        let c = control()
        let other = ProfileControl(payload: "LT:0.4,X360LS,X360A")
        var engine = try ProfileInputEngine(profile: profile([c, other]))
        try engine.begin(contact: 2, control: other.id, at: 0)
        try latch(&engine, c)
        try tap(&engine, c, 2)
        try tap(&engine, c, 2.2)
        XCTAssertEqual(engine.practiceState.leftTrigger, 0.4)
        XCTAssertEqual(engine.state.buttons, [.leftTrigger, .leftStick, .a])
        try engine.end(contact: 2, at: 2.5)
        XCTAssertEqual(engine.state, .neutral)
    }
    func testDoubleTapCanReleaseWhileAnotherSurfaceOwnsTheAimChannel() throws {
        let c = control(), stick = ProfileControl(kind: .rightStick)
        var engine = try ProfileInputEngine(profile: profile([c, stick]))
        try latch(&engine, c)
        try engine.begin(contact: 2, control: stick.id, position: .init(x: 0.75), at: 1.5)
        try tap(&engine, c, 2)
        assertHeld(engine, c)
        XCTAssertEqual(engine.state.rightStick.x, 0.75)
        try tap(&engine, c, 2.2)
        XCTAssertFalse(engine.latchedControls.contains(c.id))
        XCTAssertEqual(engine.practiceState.leftTrigger, 0)
        XCTAssertTrue(engine.state.buttons.isEmpty)
        XCTAssertEqual(engine.state.rightStick.x, 0.75)
        XCTAssertEqual(engine.capturedControl(for: 2), stick.id)
    }
    func testAcceptedOtherControlSeparatesTapPairs() throws {
        let c = control(), other = ProfileControl(actions: [.a])
        var engine = try ProfileInputEngine(profile: profile([c, other]))
        try latch(&engine, c)
        try tap(&engine, c, 2)
        try engine.begin(contact: 2, control: other.id, at: 2.1)
        try engine.end(contact: 2, at: 2.15)
        try tap(&engine, c, 2.2)
        assertHeld(engine, c)
        try tap(&engine, c, 2.4)
        XCTAssertEqual(engine.state, .neutral)
    }
    func testGlobalTurboDoesNotPulseLatchedPayloadAndSecondFingerCannotUnlatch() throws {
        let c = control()
        var engine = try ProfileInputEngine(profile: profile([c], turbo: true))
        try begin(&engine, c, 0)
        try engine.beginButton(contact: 2, control: c.id, sample: point(), at: 0.5)
        XCTAssertNil(engine.capturedControl(for: 2))
        try engine.tick(at: 1)
        try engine.tick(at: 1.011)
        assertHeld(engine, c)
        try engine.end(contact: 1, at: 1.1)
        try engine.end(contact: 2, at: 1.2)
        assertHeld(engine, c)
    }
    func testAccessibilityTogglesOnlyHeldPayloadWithoutAdvancingAnotherHoldOrMovingAim() throws {
        var c = control(); c.buttonAim.tuning.origin = .controlCenter
        let other = ProfileControl(actions: [.a], buttonBehavior: .init(holdToggle: true, holdMilliseconds: 1000))
        let held = ProfileControl(payload: "LT:0.4,X360B")
        var engine = try ProfileInputEngine(profile: profile([c, other, held]))
        try engine.begin(contact: 2, control: other.id, at: 0)
        try engine.begin(contact: 3, control: held.id, at: 0)
        try engine.activate(c.id, at: 0.1)
        assertHeld(engine, c)
        XCTAssertEqual(engine.state.rightStick, .zero)
        XCTAssertFalse(engine.latchedControls.contains(other.id))
        XCTAssertEqual(engine.nextDeadline, 1)
        try engine.activate(c.id, at: 0.2)
        XCTAssertFalse(engine.latchedControls.contains(c.id))
        XCTAssertEqual(engine.practiceState.leftTrigger, 0.4)
        XCTAssertEqual(engine.state.buttons, [.leftTrigger, .b])
        try engine.end(contact: 2, at: 0.3)
        try engine.end(contact: 3, at: 0.4)
        XCTAssertEqual(engine.state, .neutral)
    }
    func testAccessibilityCanFinishPendingPhysicalHoldAndReleaseAnActiveAimContact() throws {
        let c = control()
        var engine = try ProfileInputEngine(profile: profile([c]))
        try begin(&engine, c, 0)
        try engine.activate(c.id, at: 0.2)
        assertHeld(engine, c)
        XCTAssertNil(engine.capturedControl(for: 1))
        XCTAssertNil(engine.nextDeadline)
        try engine.end(contact: 1, at: 0.3)
        assertHeld(engine, c)
        try begin(&engine, c, 1)
        try engine.moveButtonBatch(contact: 1, samples: [point(90)], at: 1.1)
        XCTAssertGreaterThan(engine.state.rightStick.x, 0)
        try engine.activate(c.id, at: 1.2)
        XCTAssertEqual(engine.state, .neutral)
        XCTAssertNil(engine.capturedControl(for: 1))
        try engine.end(contact: 1, at: 2)
        XCTAssertEqual(engine.state, .neutral)
    }
    func testMouseAimIsSuppressedBeforeHoldAndNeverReplaysOldMotion() throws {
        let c = control(output: .mouse)
        var engine = try ProfileInputEngine(profile: profile([c]))
        try begin(&engine, c, 0)
        try engine.moveButtonBatch(contact: 1, samples: [point(80)], at: 0.5)
        XCTAssertEqual(engine.practiceState.pointerOffset, .zero)
        try engine.tick(at: 1)
        XCTAssertEqual(engine.practiceState.pointerOffset, .zero)
        try engine.moveButtonBatch(contact: 1, samples: [point(90)], at: 1.1)
        XCTAssertGreaterThan(engine.practiceState.pointerOffset.dx, 0)
    }
    func testValidationAllowsHeldPressureAndRejectsAmbiguousCombinations() throws {
        XCTAssertNoThrow(try control().validate())
        var invalid: [ProfileControl] = []
        for payload in ["", "LT:1P0.2", "X360A(D100)", "X360A(U100)", "X360A(R100)", "WAIT_100,X360A", "LT:0"] {
            var c = control(); c.payload = payload; invalid.append(c)
        }
        var c = control(); c.buttonBehavior.holdToggle = true; invalid.append(c)
        c = control(); c.buttonAim.enabled = false; invalid.append(c)
        c = control(); c.buttonAim.payloadTiming = .sendOnRelease; invalid.append(c)
        c = control(); c.buttonAim.alternate = .init(enabled: true, payload: "X360A"); invalid.append(c)
        c = control(); c.buttonDirectional.enabled = true; invalid.append(c)
        c = control(); c.autoTapEnabled = true; invalid.append(c)
        c = control(); c.macroModeEnabled = true; invalid.append(c)
        c = control(); c.doubleTapRepeatEnabled = true; invalid.append(c)
        for value in invalid { XCTAssertThrowsError(try value.validate()) }
    }
    func testNativeRoundTripVersionGuardAndUnchangedLegacyWireFormat() throws {
        let c = control(), p = try profile([c])
        let library = try ControllerProfileLibrary(activeProfileID: p.id, profiles: [p])
        let bytes = try ControllerProfileLibraryCodec.encode(library)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        XCTAssertEqual(object["version"] as? Int, 25)
        XCTAssertEqual(try ControllerProfileLibraryCodec.decode(bytes), library)
        object["version"] = 24
        XCTAssertThrowsError(try ControllerProfileLibraryCodec.decode(JSONSerialization.data(withJSONObject: object)))
        var legacy = library; legacy.profiles[0].controls[0].holdToLatchAimEnabled = false
        let oldBytes = try ControllerProfileLibraryCodec.encode(legacy)
        let oldObject = try XCTUnwrap(JSONSerialization.jsonObject(with: oldBytes) as? [String: Any])
        XCTAssertEqual(oldObject["version"] as? Int, 24)
        XCTAssertFalse(String(decoding: oldBytes, as: UTF8.self).contains("holdToLatchAimEnabled"))
        XCTAssertEqual(try ControllerProfileLibraryCodec.decode(oldBytes), legacy)
    }
    func testAndroidExportAndPresetCaptureCannotSilentlyDropMode() throws {
        let raw = """
        {"formatVersion":17,"homePageId":"p","pages":[{"id":"p","name":"Main","controls":[{"id":"a","name":"Aim","type":"BUTTON","x":20,"y":30,"w":120,"h":80,"payload":"LT:1,X360LS,X360RS","buttonAimEnabled":true,"future":{"keep":123}}]}]}
        """
        let document = try AndroidProfileDocument.parse(Data(raw.utf8))
        let plan = try AndroidProfileImportPlan.prepare(document, archiveID: UUID())
        var p = plan.profiles[0].profile
        let source = p.androidSources[0]
        let oldPreview = AndroidEditedExportPreview.prepare(profile: p, original: document, source: source)
        XCTAssertEqual(oldPreview.data, document.originalData)
        p.controls[0].holdToLatchAimEnabled = true
        let preview = AndroidEditedExportPreview.prepare(profile: p, original: document, source: source)
        XCTAssertNil(preview.data)
        XCTAssertTrue(preview.diagnostics.contains { $0.severity == .blocked && $0.message.contains("Hold to keep aiming") })
        XCTAssertThrowsError(try ButtonAimPreset.capture(control()))
        var target = control()
        let preset = ButtonAimPreset(payload: "X360A", settings: .init(enabled: true))
        try preset.apply(to: &target, scope: .tuningOnly)
        XCTAssertTrue(target.holdToLatchAimEnabled)
        try preset.apply(to: &target, scope: .complete)
        XCTAssertFalse(target.holdToLatchAimEnabled)
    }
}
