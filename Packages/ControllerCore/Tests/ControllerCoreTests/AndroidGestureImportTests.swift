import Foundation
import XCTest
@testable import ControllerCore

final class AndroidGestureImportTests: XCTestCase {
    private typealias Fields = [String: Any]

    private func button(_ name: String, _ payload: String, _ options: Fields = [:]) -> Fields {
        let base: Fields = ["id": name, "name": name, "type": "BUTTON", "payload": payload,
                            "x": 10, "y": 20, "w": 90, "h": 70]
        return base.merging(options) { _, option in option }
    }

    private func plan(_ controls: [Fields], boost: Int = 0) throws -> AndroidProfileImportPlan {
        let page: Fields = ["id": "walk", "name": "Walk", "controls": controls]
        let profile: Fields = ["formatVersion": 18, "homePageId": "walk", "pages": [page], "aimStartBoostPercent": boost]
        let transfer: Fields = ["fileType": "simplecontroller-profile", "transferVersion": 1,
                                "profileName": "New gestures", "profile": profile]
        let bytes = try JSONSerialization.data(withJSONObject: transfer)
        return try .prepare(.parse(bytes), archiveID: UUID())
    }

    private func saveAndReopen(_ plan: AndroidProfileImportPlan) throws -> ControllerProfile {
        let reference = try AndroidSourceArchiveReference(sha256: plan.sourceSHA256,
            byteCount: plan.sourceByteCount, displayName: "Android.json")
        let library = try plan.merged(into: .default, source: reference)
        let restored = try ControllerProfileLibraryCodec.decode(ControllerProfileLibraryCodec.encode(library))
        XCTAssertEqual(restored.activeProfile, ControllerProfileLibrary.default.activeProfile)
        return try XCTUnwrap(restored.profiles.last)
    }

    func testTripleTapHoldAndRepeatSurviveNativeSaveAndActuallyRepeat() throws {
        let result = try plan([
            button("A", "X360A", ["holdToggle": true, "holdDurationMs": 1000, "holdFiresImmediately": true,
                                  "tripleTapRepeatEnabled": true, "autoTapIntervalMs": 120]),
            button("B", "X360B", ["doubleTapRepeatEnabled": true]),
            button("RB", "X360RB", ["tapToHoldEnabled": true]),
            button("Pickup", "X360LB", ["centerLeftStickBeforePress": true])
        ])
        XCTAssertEqual(result.archivedOnlyControlCount, 0)
        let p = try saveAndReopen(result)
        XCTAssertEqual(p.controls.map(\.repeatGesture), [.tripleTap, .doubleTap, .off, .off])
        XCTAssertEqual(p.controls.filter(\.tapToHoldEnabled).map(\.name), ["RB"])
        XCTAssertEqual(p.controls.filter(\.centerLeftStickBeforePress).map(\.name), ["Pickup"])
        let face = try XCTUnwrap(p.controls.first)
        XCTAssertEqual(face.buttonBehavior, .init(holdToggle: true, holdMilliseconds: 1000))
        XCTAssertTrue(face.holdFiresImmediately)
        XCTAssertEqual(face.autoTapIntervalMilliseconds, 120)
        var engine = try ProfileInputEngine(profile: p)
        for i in 0..<3 {
            let time = 0.15 * Double(i)
            try engine.begin(contact: i, control: face.id, at: time)
            XCTAssertEqual(engine.state.buttons, [.a])
            try engine.end(contact: i, at: time + 0.05)
            XCTAssertEqual(engine.latchedControls.contains(face.id), i == 2)
        }
        try engine.tick(at: 0.42)
        XCTAssertEqual(engine.state.buttons, [.a])
        try engine.begin(contact: 4, control: face.id, at: 0.43)
        try engine.end(contact: 4, at: 0.46)
        XCTAssertTrue(engine.state.isNeutral)
    }

    func testFocusScopeAndFineMovementStrengthAreRecognized() throws {
        let aim: Fields = ["buttonAimEnabled": true, "buttonAimOutput": "RIGHT_STICK",
                           "holdDurationMs": 1000, "holdToLatchAimEnabled": true]
        let result = try plan([
            button("Focus", "X360LS,X360RS", ["tapToHoldEnabled": true]),
            button("Aim and focus", "LT:1.0,X360LS,X360RS", aim),
            button("Scope", "LT:0.75,X360RS(D200)(U200)", aim)
        ], boost: 12)
        XCTAssertEqual(result.profiles.first?.aimStartBoostPercent, 12)
        let p = try saveAndReopen(result)
        XCTAssertEqual(p.controls.filter(\.togglesStandaloneFocus).map(\.name), ["Focus"])
        XCTAssertEqual(p.controls.filter(\.togglesFocusOnTap).map(\.name), ["Aim and focus"])
        XCTAssertEqual(p.controls.filter(\.togglesFocusWhileScoped).map(\.name), ["Scope"])
        let pad = try XCTUnwrap(p.controls.first(where: \.togglesFocusOnTap))
        var engine = try ProfileInputEngine(profile: p, startTriggerAimOnTouch: true)
        try engine.beginButton(contact: 1, control: pad.id, sample: .init(x: 40, y: 35, width: 90, height: 70), at: 0)
        XCTAssertEqual(engine.practiceState.leftTrigger, 1)
        try engine.moveButtonBatch(contact: 1, samples: [.init(x: 100, y: 35, width: 90, height: 70)], at: 0.1)
        XCTAssertGreaterThan(engine.state.rightStick.x, 0)
    }

    func testDrivingSteeringInversionAndNitroRetainTheirDistinctModes() throws {
        let steering: Fields = ["buttonAimEnabled": true, "buttonAimOutput": "LEFT_STICK",
                                "buttonAimStickFullDisplacementPx": 88, "buttonAimStickDeadzonePx": 10]
        var drive = steering
        drive["buttonAimStickInputMapping"] = "DRIVE_AND_BRAKE"
        drive["buttonAimNitroPayload"] = "X360LS"
        var vertical = steering
        vertical["buttonAimStickInputMapping"] = "VERTICAL_TO_HORIZONTAL"
        vertical["buttonAimInvertX"] = true
        let result = try plan([button("Drive", "RT:1.0", drive), button("Steer", "", vertical)])
        let p = try saveAndReopen(result)
        XCTAssertEqual(p.controls.map(\.buttonAim.stickInputMapping), [.driveAndBrake, .verticalToHorizontal])
        XCTAssertEqual(p.controls.map(\.buttonAim.invertX), [false, true])
        let pad = try XCTUnwrap(p.controls.first)
        XCTAssertEqual(pad.buttonAim.nitroPayload, "X360LS")
        var engine = try ProfileInputEngine(profile: p)
        try engine.beginButton(contact: 1, control: pad.id, sample: .init(x: 45, y: 35, width: 90, height: 70), at: 0)
        XCTAssertEqual(engine.practiceState.rightTrigger, 1)
        try engine.moveButtonBatch(contact: 1, samples: [.init(x: 45, y: 130, width: 90, height: 70)], at: 0.1)
        XCTAssertEqual(engine.practiceState.rightTrigger, 0)
        XCTAssertEqual(engine.practiceState.leftTrigger, 1)
    }

    func testStickEdgeAndCenterButtonUseLocalCommands() throws {
        let stick = button("Move", "STICK_L", ["type": "STICK", "stickPlusMode": true,
            "boostThreshold": 0.95, "superBoostThreshold": 0.99, "rightBoostCommand": "",
            "rightSuperBoostCommand": "AUTO_CENTER_TOGGLE", "stickPlusEdgeRearmHysteresis": 0.04])
        let result = try plan([stick, button("Auto", "AUTO_CENTER_ON")])
        let p = try saveAndReopen(result)
        let move = try XCTUnwrap(p.controls.first)
        XCTAssertEqual(move.stickPlusEdgeRearmHysteresis, 0.04)
        let auto = try XCTUnwrap(p.controls.first(where: \.isAutoCenterAction))
        var engine = try ProfileInputEngine(profile: p)
        try engine.begin(contact: 1, control: move.id, position: .init(x: 1), at: 0)
        XCTAssertEqual(engine.autoCenterOverride, false)
        try engine.end(contact: 1, at: 0.1)
        try engine.begin(contact: 2, control: auto.id, at: 0.2)
        XCTAssertEqual(engine.autoCenterOverride, true)
        XCTAssertEqual(engine.state.leftStick, .zero)
    }

    func testFormat18CanKeepAll128ControlsAndDoesNotPartiallyImport129() throws {
        let controls = (0..<128).map { button("Key \($0)", "X360A", ["tapToHoldEnabled": true]) }
        let result = try plan(controls)
        XCTAssertEqual(result.convertedControlCount, 128)
        let saved = try saveAndReopen(result)
        XCTAssertEqual(saved.controls.count, 128)
        XCTAssertEqual(saved.androidSources.first?.controls.count, 128)
        let oversized = try plan(controls + [button("One extra", "X360B")])
        XCTAssertTrue(oversized.profiles.isEmpty)
        XCTAssertEqual(oversized.archivedOnlyControlCount, 129)
    }
}
