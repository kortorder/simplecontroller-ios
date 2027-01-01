import Foundation
import XCTest
@testable import ControllerCore

final class DriveAndBrakeTests: XCTestCase {
    private func pad(nitro: String = "X360LS") -> ProfileControl {
        var control = ProfileControl(name: "Drive + brake", payload: "RT:1.0",
            buttonAim: .init(enabled: true, tuning: .init(output: .leftStick, fullDisplacement: 48, deadzone: 4),
                             stickInputMapping: .driveAndBrake))
        control.buttonAim.nitroPayload = nitro
        return control
    }
    private func profile(_ controls: [ProfileControl], turbo: Bool = false) throws -> ControllerProfile {
        let placements = controls.map { ProfilePlacement(id: $0.id, position: .init(x: 0.5, y: 0.5)) }
        return try .init(controls: controls, portrait: placements, landscape: placements, turboEnabled: turbo)
    }
    // Offset the initial touch from the center and allow points beyond the frame.
    private func point(_ dx: Double = 0, _ dy: Double = 0) -> ButtonPointerSample {
        .init(x: 32 + dx, y: 24 + dy, width: 100, height: 90)
    }
    private func start(_ e: inout ProfileInputEngine, _ c: ProfileControl, _ time: Double) throws {
        try e.beginButton(contact: 1, control: c.id, sample: point(), at: time)
    }
    private func tap(_ e: inout ProfileInputEngine, _ c: ProfileControl, _ time: Double) throws {
        try start(&e, c, time)
        try e.end(contact: 1, at: time + 0.05)
    }
    private func check(_ e: ProfileInputEngine, x: Double, brake: Bool,
                       file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(e.practiceState.leftTrigger, brake ? 1 : 0, file: file, line: line)
        XCTAssertEqual(e.practiceState.rightTrigger, brake ? 0 : 1, file: file, line: line)
        XCTAssertEqual(e.state.buttons.contains(.leftTrigger), brake, file: file, line: line)
        XCTAssertEqual(e.state.buttons.contains(.rightTrigger), !brake, file: file, line: line)
        XCTAssertEqual(e.state.leftStick, .init(x: x), file: file, line: line)
        XCTAssertEqual(e.state.rightStick, .zero, file: file, line: line)
    }

    func testSwitchesWithoutLiftingAndMatchesExistingReversedBrakePolarity() throws {
        let c = pad()
        var e = try ProfileInputEngine(profile: profile([c]))
        try start(&e, c, 0)
        check(e, x: 0, brake: false)
        let motions: [(Double, Double, Double, Bool)] = [
            (-26, 3, -0.5, false), (100, -5, 1, false),
            (6, -26, 0.5, true), (-7, -100, 1, true),
            (0, 0, 0, true), (4, 26, -0.5, true), (3, 100, -1, true),
            (-48, 7, -1, false), (0, 0, 0, false)
        ]
        for (index, motion) in motions.enumerated() {
            try e.moveButtonBatch(contact: 1, samples: [point(motion.0, motion.1)], at: Double(index + 1) / 10)
            check(e, x: motion.2, brake: motion.3)
        }
        try e.end(contact: 1, at: 1)
        XCTAssertEqual(e.practiceState, .neutral)
        XCTAssertNil(e.nextDeadline)
    }

    func testExtraPointOfDriftOnlyDelaysBrakeEntry() throws {
        let c = pad()
        for sign in [-1.0, 1.0] {
            var e = try ProfileInputEngine(profile: profile([c]))
            try start(&e, c, 0)
            // A shallow diagonal used to engage the brake at just over 4 points.
            try e.moveButtonBatch(contact: 1, samples: [point(26, 0), point(26, sign * 31)], at: 0.1)
            check(e, x: 0.5, brake: false)
            try e.moveButtonBatch(contact: 1, samples: [point(26, sign * 31.5)], at: 0.2)
            XCTAssertEqual(e.practiceState.leftTrigger, 1)
            XCTAssertEqual(e.practiceState.rightTrigger, 0)
            XCTAssertEqual(e.state.leftStick.x, -sign * 0.625, accuracy: 1e-10)
            // The old 4.5 point lead must still suffice to accelerate again.
            try e.moveButtonBatch(contact: 1, samples: [point(26, sign * 21.5)], at: 0.3)
            check(e, x: 0.5, brake: false)
            try e.end(contact: 1, at: 0.4)
            XCTAssertEqual(e.practiceState, .neutral)
        }
    }

    func testDiagonalJitterKeepsLastPedalAndAllCoalescedSamplesCount() throws {
        let c = pad()
        var e = try ProfileInputEngine(profile: profile([c]))
        try start(&e, c, 0)
        try e.moveButtonBatch(contact: 1, samples: [point(0, 4), point(26, 28)], at: 0.1)
        check(e, x: 0.5, brake: false)
        try e.moveButtonBatch(contact: 1, samples: [point(0, 40), point(29, 26), point(27, 26)], at: 0.2)
        check(e, x: -0.5, brake: true)
        try e.moveButtonBatch(contact: 1, samples: [point(0, 0), point(3, 1)], at: 0.3)
        check(e, x: 0, brake: true)
        try e.end(contact: 1, at: 0.4)
        try start(&e, c, 0.5)
        check(e, x: 0, brake: false)
        XCTAssertFalse(e.state.buttons.contains(.leftStick))
    }

    func testDoubleTapAndDragPulsesOnlyChosenActionWhileSwitchingPedals() throws {
        let c = pad(nitro: "X360A")
        var e = try ProfileInputEngine(profile: profile([c]))
        try tap(&e, c, 0)
        XCTAssertEqual(e.practiceState, .neutral)
        try start(&e, c, 0.2)
        XCTAssertEqual(e.state.buttons, [.rightTrigger, .a])
        XCTAssertEqual(try XCTUnwrap(e.nextDeadline), 0.4, accuracy: 1e-10)
        try e.moveButtonBatch(contact: 1, samples: [point(0, -48)], at: 0.399)
        XCTAssertEqual(e.state.buttons, [.leftTrigger, .a])
        check(e, x: 1, brake: true)
        try e.tick(at: 0.4)
        XCTAssertEqual(e.state.buttons, [.leftTrigger])
        try e.tick(at: 2)
        check(e, x: 1, brake: true)
        XCTAssertNil(e.nextDeadline)
        try e.end(contact: 1, at: 2.1)
        XCTAssertEqual(e.practiceState, .neutral)
    }

    func testQuickLiftFinishesNitroOnlyAndThirdTapCannotRetrigger() throws {
        let c = pad()
        var e = try ProfileInputEngine(profile: profile([c]))
        try tap(&e, c, 0)
        try tap(&e, c, 0.2)
        XCTAssertEqual(e.state.buttons, [.leftStick])
        XCTAssertEqual(e.practiceState.rightTrigger, 0)
        XCTAssertEqual(e.practiceState.leftTrigger, 0)
        try tap(&e, c, 0.3)
        try e.tick(at: 0.4)
        XCTAssertEqual(e.practiceState, .neutral)
        try start(&e, c, 0.45)
        XCTAssertEqual(e.state.buttons, [.rightTrigger])
    }

    func testBriefSteerLongPressCancelledTapOutsideTapTimeoutAndInterveningButtonCannotBoost() throws {
        let c = pad(), other = ProfileControl(name: "Horn", payload: "X360B")
        for scenario in 0...6 {
            var e = try ProfileInputEngine(profile: profile([c, other]))
            try start(&e, c, 0)
            switch scenario {
            case 0: try e.endButton(contact: 1, finalSamples: [point(0, 7), point()], at: 0.04)
            case 1: try e.end(contact: 1, at: 0.26)
            case 2: try e.cancel(contact: 1, at: 0.03)
            case 3: try e.end(contact: 1, at: 0.03)
            case 4: try e.end(contact: 1, at: 0.03)
            case 5:
                try e.end(contact: 1, at: 0.03)
                try e.begin(contact: 2, control: other.id, at: 0.06)
                try e.end(contact: 2, at: 0.09)
            default:
                try e.end(contact: 1, at: 0.03)
                e.releaseAll()
            }
            try e.beginButton(contact: 1, control: c.id, sample: scenario == 3 ? point(30) : point(), at: scenario == 4 ? 0.4 : 0.3)
            XCTAssertEqual(e.state.buttons, [.rightTrigger], "scenario \(scenario)")
        }
    }

    func testCancellationPageChangeAndReleaseAllClearNitroAndBrakeImmediately() throws {
        let c = pad()
        var p = try profile([c]); try p.addPage(name: "Walk")
        for scenario in 0...2 {
            var e = try ProfileInputEngine(profile: p)
            try tap(&e, c, 0)
            try start(&e, c, 0.15)
            try e.moveButtonBatch(contact: 1, samples: [point(0, 48)], at: 0.2)
            XCTAssertEqual(e.state.buttons, [.leftTrigger, .leftStick])
            switch scenario {
            case 0: try e.cancel(contact: 1, at: 0.21)
            case 1: _ = try e.selectPage(p.pages[1].id, at: 0.21)
            default: e.releaseAll()
            }
            XCTAssertEqual(e.practiceState, .neutral)
            XCTAssertNil(e.nextDeadline)
            try e.tick(at: 1)
            XCTAssertEqual(e.practiceState, .neutral)
        }
    }

    func testUnassignedNitroAndTurboCannotPulsePedals() throws {
        let c = pad(nitro: "")
        var e = try ProfileInputEngine(profile: profile([c], turbo: true))
        try tap(&e, c, 0)
        try start(&e, c, 0.2)
        XCTAssertEqual(e.state.buttons, [.rightTrigger])
        try e.moveButtonBatch(contact: 1, samples: [point(0, -48)], at: 0.21)
        for time in [0.225, 0.3, 0.395, 0.499, 1.0] {
            try e.tick(at: time)
            XCTAssertEqual(e.state.buttons, [.leftTrigger])
        }
        XCTAssertNil(e.nextDeadline)
    }

    func testIndependentTriggerAndStickClickOwnersSurviveDriveReleaseAndPulseExpiry() throws {
        let c = pad(), other = ProfileControl(name: "Independent", payload: "LT:0.5,X360LS")
        var e = try ProfileInputEngine(profile: profile([c, other]))
        try e.begin(contact: 2, control: other.id, at: 0)
        try tap(&e, c, 0.05)
        try start(&e, c, 0.2)
        XCTAssertEqual(e.practiceState.leftTrigger, 0.5)
        XCTAssertEqual(e.practiceState.rightTrigger, 1)
        try e.moveButtonBatch(contact: 1, samples: [point(0, 40)], at: 0.25)
        XCTAssertEqual(e.practiceState.leftTrigger, 1)
        try e.end(contact: 1, at: 0.3)
        try e.tick(at: 0.4)
        XCTAssertEqual(e.practiceState.leftTrigger, 0.5)
        XCTAssertEqual(e.state.buttons, [.leftTrigger, .leftStick])
        try e.end(contact: 2, at: 0.5)
        XCTAssertEqual(e.practiceState, .neutral)
    }

    func testCombinedPadBackupAndPresetVersionsPreventSilentDowngrade() throws {
        let control = pad()
        XCTAssertEqual(control.outputTargets, [.leftStick, .leftStickClick, .leftTrigger, .rightTrigger])
        let p = try profile([control])
        var library = try ControllerProfileLibrary(activeProfileID: p.id, profiles: [p])
        let preset = try SettingsPreset.capture(control, category: .buttonAim, name: "Driver", at: 0)
        let settings = SettingsPresetLibrary(entries: [preset])
        let encoded = try SettingsPresetLibraryCodec.encode(settings)
        XCTAssertEqual(try SettingsPresetLibraryCodec.decode(encoded), settings)
        var settingsJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        XCTAssertEqual(settingsJSON["version"] as? Int, 6)
        settingsJSON["version"] = 5
        XCTAssertThrowsError(try SettingsPresetLibraryCodec.decode(JSONSerialization.data(withJSONObject: settingsJSON)))
        for presetOnly in [false, true] {
            if presetOnly {
                let ordinary = try profile([ProfileControl(name: "A", payload: "X360A")])
                library = try ControllerProfileLibrary(activeProfileID: ordinary.id, profiles: [ordinary])
                library.settingsPresets = settings
            }
            let bytes = try ControllerProfileLibraryCodec.encode(library)
            XCTAssertEqual(try ControllerProfileLibraryCodec.decode(bytes), library)
            var json = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
            XCTAssertEqual(json["version"] as? Int, 27)
            json["version"] = 26
            XCTAssertThrowsError(try ControllerProfileLibraryCodec.decode(JSONSerialization.data(withJSONObject: json)))
        }
    }

    func testDrivePresetCannotSilentlyChangeOtherButtonActions() throws {
        let settings = try ButtonAimPreset.capture(pad())
        var target = ProfileControl(name: "Fire", payload: "LT:1.0")
        let original = target
        XCTAssertThrowsError(try settings.apply(to: &target, scope: .tuningOnly))
        XCTAssertEqual(target, original)
        try settings.apply(to: &target, scope: .complete)
        XCTAssertEqual(target.buttonAim, pad().buttonAim)
        XCTAssertEqual(target.id, original.id)
        var other = pad(nitro: "X360A")
        try settings.apply(to: &other, scope: .tuningOnly)
        XCTAssertEqual(other.buttonAim.nitroPayload, "X360A")
    }

    func testBadDriveBindingsAreRejectedBeforeGameplay() throws {
        for token in ["LT:1.0", "X360A,X360Y", "X360B(U200)", "X360X(D250)", "W", "X360GUIDE", "RELEASE_ALL"] {
            XCTAssertThrowsError(try pad(nitro: token).validate(), token)
        }
        for change: (inout ProfileControl) -> Void in [
            { $0.buttonAim.enabled = false }, { $0.buttonDirectional.enabled = true },
            { $0.buttonAim.tuning.output = .rightStick }, { $0.buttonAim.tuning.origin = .controlCenter },
            { $0.buttonAim.stickInputMapping = .standard }, { $0.buttonAim.invertX = true },
            { $0.buttonBehavior.holdToggle = true }, { $0.payload = "RT:1.0(U200)" },
            { $0.payload = "RT:0.5" }, { $0.payload = "LT:1.0" }
        ] {
            var control = pad()
            change(&control)
            XCTAssertThrowsError(try control.validate())
        }
    }
}
