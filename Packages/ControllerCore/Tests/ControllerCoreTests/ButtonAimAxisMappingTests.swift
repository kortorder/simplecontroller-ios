import CryptoKit
import Foundation
import XCTest
@testable import ControllerCore

final class ButtonAimAxisMappingTests: XCTestCase {
    private func control(mapping: ButtonAimStickInputMapping = .standard, invertX: Bool = false,
                         payload: String = "RT:1.0", origin: ButtonAimOrigin = .initialTouch,
                         autoCenter: Bool = true) -> ProfileControl {
        .init(name: "Steering", payload: payload, buttonAim: .init(enabled: true,
            tuning: .init(output: .leftStick, origin: origin, fullDisplacement: 48, deadzone: 4, autoCenter: autoCenter),
            stickInputMapping: mapping, invertX: invertX))
    }
    private func profile(_ controls: [ProfileControl]) throws -> ControllerProfile {
        let placements = controls.map { ProfilePlacement(id: $0.id, position: .init(x: 0.5, y: 0.5)) }
        return try .init(controls: controls, portrait: placements, landscape: placements)
    }
    private func library(_ controls: [ProfileControl]) throws -> ControllerProfileLibrary {
        let p = try profile(controls)
        return try .init(activeProfileID: p.id, profiles: [p])
    }
    private func point(_ x: Double = 50, _ y: Double = 50, width: Double = 100, height: Double = 100) -> ButtonPointerSample {
        .init(x: x, y: y, width: width, height: height)
    }
    private func vector(_ sample: ButtonPointerSample, _ settings: ButtonAimSettings, origin: ButtonPointerSample? = nil) -> StickPosition {
        ButtonGestureRuntime.vector(sample: sample, origin: origin ?? point(), tuning: settings.tuning,
                                    mapping: settings.stickInputMapping, invertX: settings.invertX)
    }
    private func object(_ data: Data) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
    func testDefaultSettingsBytesMatchFrozenBuild43AndNewKeysAreOmitted() throws {
        // Captured from the unchanged 1.0.4 (43) ControllerCore dynamic library.
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let settings = control().buttonAim
        let bytes = try encoder.encode(settings)
        XCTAssertEqual(bytes.count, 883)
        XCTAssertEqual(SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined(),
                       "3b14ebca4d28b1df7d0e57bb8407fb7cd1a1abd87e7f575e31f42084323b6a7f")
        XCTAssertNil(try object(bytes)["stickInputMapping"])
        XCTAssertNil(try object(bytes)["invertX"])
        XCTAssertEqual(try JSONDecoder().decode(ButtonAimSettings.self, from: bytes), settings)
    }
    func testReversingHorizontalPreservesVerticalResponseAndAllOtherTuning() throws {
        for curve in [StickResponseMode.linear, .perAxis, .radial] {
            for invertY in [false, true] {
                var base = control().buttonAim; base.tuning.stickResponse = curve
                base.tuning.sensitivity = 1.7; base.tuning.invertY = invertY
                var reversed = base; reversed.invertX = true
                for sample in [point(76, 24), point(24, 76), point(50, 80)] {
                    let a = vector(sample, base), b = vector(sample, reversed)
                    XCTAssertEqual(b.x, -a.x, accuracy: 1e-12)
                    XCTAssertEqual(b.y, a.y, accuracy: 1e-12)
                }
            }
        }
    }
    func testVerticalMappingIgnoresHorizontalBeforeDeadzoneAndNormalization() throws {
        let settings = control(mapping: .verticalToHorizontal).buttonAim
        for x in [-1000.0, 0, 50, 100, 1000] {
            for y in [46.0, 50, 54] { XCTAssertEqual(vector(point(x, y), settings), .zero) }
            XCTAssertEqual(vector(point(x, 24), settings), .init(x: -0.5))
            XCTAssertEqual(vector(point(x, 76), settings), .init(x: 0.5))
            XCTAssertEqual(vector(point(x, -1000), settings), .init(x: -1))
            XCTAssertEqual(vector(point(x, 1000), settings), .init(x: 1))
        }
    }
    func testVerticalReverseIsIndependentOfVerticalInversionAndResponseCurve() throws {
        for curve in [StickResponseMode.linear, .perAxis, .radial] {
            for invertY in [false, true] {
                var settings = control(mapping: .verticalToHorizontal, invertX: true).buttonAim
                settings.tuning.stickResponse = curve; settings.tuning.sensitivity = 2; settings.tuning.invertY = invertY
                let expected = curve == .linear ? 1 : sqrt(0.5)
                let up = vector(point(1000, 24), settings), down = vector(point(-1000, 76), settings)
                XCTAssertEqual(up.x, expected, accuracy: 1e-12); XCTAssertEqual(down.x, -expected, accuracy: 1e-12)
                XCTAssertEqual(up.y, 0); XCTAssertEqual(down.y, 0)
            }
        }
    }
    func testCenterMappingUsesPanelHalfHeightRegardlessOfWidthAndSavedTouchDistance() throws {
        var settings = control(mapping: .verticalToHorizontal, origin: .controlCenter).buttonAim
        settings.tuning.fullDisplacement = 1200; settings.tuning.deadzone = 1000
        for width in [20.0, 40, 200] {
            for x in [-1000.0, 0, 1000] {
                XCTAssertEqual(vector(point(x, 0, width: width, height: 200), settings), .init(x: -1))
                XCTAssertEqual(vector(point(x, 50, width: width, height: 200), settings), .init(x: -0.5))
                XCTAssertEqual(vector(point(x, 100, width: width, height: 200), settings), .zero)
                XCTAssertEqual(vector(point(x, 150, width: width, height: 200), settings), .init(x: 0.5))
                XCTAssertEqual(vector(point(x, 200, width: width, height: 200), settings), .init(x: 1))
            }
        }
    }
    func testThreeVerticalPanelsPreserveIndependentTriggerPayloadsAndCenterOnLift() throws {
        for (payload, invert, lt, rt) in [("RT:1.0", false, 0.0, 1.0), ("LT:1.0", true, 1.0, 0.0), ("", false, 0.0, 0.0)] {
            let c = control(mapping: .verticalToHorizontal, invertX: invert, payload: payload)
            var e = try ProfileInputEngine(profile: profile([c]))
            try e.beginButton(contact: 1, control: c.id, sample: point(), at: 0)
            XCTAssertEqual(e.practiceState.leftTrigger, lt); XCTAssertEqual(e.practiceState.rightTrigger, rt)
            try e.moveButtonBatch(contact: 1, samples: [point(80, 24)], at: 0.1)
            XCTAssertEqual(e.state.leftStick, .init(x: invert ? 0.5 : -0.5))
            XCTAssertEqual(e.practiceState.leftTrigger, lt); XCTAssertEqual(e.practiceState.rightTrigger, rt)
            try e.moveButtonBatch(contact: 1, samples: [point(20, 76)], at: 0.2)
            XCTAssertEqual(e.state.leftStick, .init(x: invert ? -0.5 : 0.5))
            try e.end(contact: 1, at: 0.3)
            XCTAssertEqual(e.practiceState, .neutral)
        }
    }
    func testCenterMappingAppliesOnInitialTouchAndFinalCoalescedSample() throws {
        let c = control(mapping: .verticalToHorizontal, invertX: true, origin: .controlCenter)
        var e = try ProfileInputEngine(profile: profile([c]))
        try e.beginButton(contact: 1, control: c.id, sample: point(20, 50, width: 40, height: 200), at: 0)
        XCTAssertEqual(e.state.leftStick, .init(x: 0.5))
        try e.endButton(contact: 1, finalSamples: [point(1000, 200, width: 40, height: 200)], at: 0.1)
        XCTAssertEqual(e.practiceState, .neutral)
    }
    func testAlternateUsesTheSameTransformOnItsOwnStickChannel() throws {
        var c = control(mapping: .verticalToHorizontal, invertX: true)
        c.buttonAim.alternate = .init(enabled: true, payload: "LT:1.0", tuning: .init(output: .rightStick, fullDisplacement: 48, deadzone: 4))
        var e = try ProfileInputEngine(profile: profile([c]))
        try e.beginButton(contact: 1, control: c.id, sample: point(), at: 0)
        try e.moveButtonBatch(contact: 1, samples: [point(50, 24)], at: 0.1)
        XCTAssertEqual(e.state.leftStick.x, 0.5); XCTAssertEqual(e.practiceState.rightTrigger, 1)
        try e.end(contact: 1, at: 0.2)
        XCTAssertEqual(e.buttonAlternatePhases[c.id], .alternateArmed)
        try e.beginButton(contact: 1, control: c.id, sample: point(), at: 1)
        try e.moveButtonBatch(contact: 1, samples: [point(1000, 76)], at: 1.1)
        XCTAssertEqual(e.state.rightStick, .init(x: -0.5)); XCTAssertEqual(e.state.leftStick, .zero)
        XCTAssertEqual(e.practiceState.leftTrigger, 1); XCTAssertEqual(e.practiceState.rightTrigger, 0)
        try e.cancel(contact: 1, at: 1.2); XCTAssertEqual(e.practiceState, .neutral)
    }
    func testLatchThresholdAndRetouchUseTransformWithoutReleasingHeldPayload() throws {
        var c = control(mapping: .verticalToHorizontal, invertX: true, payload: "LT:1.0,X360RS")
        c.holdToLatchAimEnabled = true; c.buttonBehavior.holdMilliseconds = 1000
        var e = try ProfileInputEngine(profile: profile([c]))
        try e.beginButton(contact: 1, control: c.id, sample: point(), at: 0)
        try e.moveButtonBatch(contact: 1, samples: [point(80, 24)], at: 0.5)
        XCTAssertEqual(e.practiceState, .neutral)
        try e.tick(at: 1)
        XCTAssertEqual(e.state.leftStick, .init(x: 0.5)); XCTAssertEqual(e.practiceState.leftTrigger, 1)
        try e.end(contact: 1, at: 1.1)
        XCTAssertEqual(e.state.leftStick, .zero); XCTAssertTrue(e.latchedControls.contains(c.id))
        try e.beginButton(contact: 1, control: c.id, sample: point(), at: 2)
        try e.moveButtonBatch(contact: 1, samples: [point(20, 76)], at: 2.1)
        XCTAssertEqual(e.state.leftStick, .init(x: -0.5)); XCTAssertEqual(e.practiceState.leftTrigger, 1)
        try e.end(contact: 1, at: 2.2)
        XCTAssertEqual(e.state.leftStick, .zero); XCTAssertTrue(e.state.buttons.contains(.rightStick))
        e.releaseAll(); try e.tick(at: 10); XCTAssertEqual(e.practiceState, .neutral)
    }
    func testIgnoredHorizontalDragCannotTakeOverRetainedStick() throws {
        let prior = ProfileControl(kind: .leftStick, stickBehavior: .init(autoCenter: false))
        let c = control(mapping: .verticalToHorizontal, autoCenter: false)
        var e = try ProfileInputEngine(profile: profile([prior, c]))
        try e.begin(contact: 1, control: prior.id, position: .init(x: 0.7), at: 0)
        try e.end(contact: 1, at: 0.1)
        try e.beginButton(contact: 2, control: c.id, sample: point(), at: 1)
        try e.moveButtonBatch(contact: 2, samples: [point(1000, 50), point(-1000, 58)], at: 1.1)
        XCTAssertEqual(e.state.leftStick.x, 0.7)
        XCTAssertNotNil(e.retainedSticks[prior.id]); XCTAssertNil(e.retainedSticks[c.id])
        try e.moveButtonBatch(contact: 2, samples: [point(-1000, 76)], at: 1.2)
        XCTAssertEqual(e.state.leftStick, .init(x: 0.5)); XCTAssertNil(e.retainedSticks[prior.id])
        try e.end(contact: 2, at: 1.3)
        XCTAssertEqual(e.retainedSticks[c.id], .init(x: 0.5))
        e.releaseAll(); try e.tick(at: 10); XCTAssertEqual(e.practiceState, .neutral)
    }
    func testCancelReleaseAllAndPageChangesClearRetainedTransformedInput() throws {
        for action in 0...2 {
            let c = control(mapping: .verticalToHorizontal, autoCenter: false)
            var p = try profile([c]); try p.addPage(name: "Other")
            var e = try ProfileInputEngine(profile: p)
            try e.beginButton(contact: 1, control: c.id, sample: point(), at: 0)
            try e.moveButtonBatch(contact: 1, samples: [point(50, 76)], at: 0.1)
            switch action {
            case 0: try e.cancel(contact: 1, at: 0.2)
            case 1: e.releaseAll()
            default: _ = try e.selectPage(p.pages[1].id, at: 0.2)
            }
            try e.end(contact: 1, at: 1); try e.tick(at: 10)
            XCTAssertEqual(e.practiceState, .neutral); XCTAssertTrue(e.retainedSticks.isEmpty)
        }
    }
    func testNativeVersion26ForEitherTransformAndVersion25ForUnchangedFocus() throws {
        for c in [control(mapping: .verticalToHorizontal), control(invertX: true)] {
            let saved = try library([c]), bytes = try ControllerProfileLibraryCodec.encode(saved)
            XCTAssertEqual(try ControllerProfileLibraryCodec.decode(bytes), saved)
            var json = try object(bytes); XCTAssertEqual(json["version"] as? Int, 26)
            for version in [24, 25] {
                json["version"] = version
                XCTAssertThrowsError(try ControllerProfileLibraryCodec.decode(JSONSerialization.data(withJSONObject: json)))
            }
        }
        var focus = control(payload: "LT:1.0,X360RS,X360LS"); focus.holdToLatchAimEnabled = true
        XCTAssertEqual(try object(ControllerProfileLibraryCodec.encode(library([focus])))["version"] as? Int, 25)
        XCTAssertEqual(try object(ControllerProfileLibraryCodec.encode(library([control()])))["version"] as? Int, 24)
    }
    func testDormantTransformStillRequiresVersion26AndInvalidEnumsAreRejected() throws {
        var c = control(invertX: true); c.buttonAim.enabled = false
        let bytes = try ControllerProfileLibraryCodec.encode(library([c]))
        XCTAssertEqual(try object(bytes)["version"] as? Int, 26)
        let encoder = JSONEncoder()
        var json = try object(encoder.encode(c.buttonAim)); json["stickInputMapping"] = "rotateEverything"
        XCTAssertThrowsError(try JSONDecoder().decode(ButtonAimSettings.self, from: JSONSerialization.data(withJSONObject: json)))
        json["stickInputMapping"] = "standard"; json["invertX"] = 1
        XCTAssertThrowsError(try JSONDecoder().decode(ButtonAimSettings.self, from: JSONSerialization.data(withJSONObject: json)))
    }
    func testTimedLatchAloneRequiresVersion26WithoutAddingAxisSettings() throws {
        var scope = control(payload: "LT:1.0,X360RS(D200)(U200)")
        scope.holdToLatchAimEnabled = true
        let saved = try library([scope]), bytes = try ControllerProfileLibraryCodec.encode(saved)
        XCTAssertEqual(try ControllerProfileLibraryCodec.decode(bytes), saved)
        XCTAssertFalse(String(decoding: bytes, as: UTF8.self).contains("stickInputMapping"))
        XCTAssertFalse(String(decoding: bytes, as: UTF8.self).contains("invertX"))
        var json = try object(bytes); XCTAssertEqual(json["version"] as? Int, 26)
        json["version"] = 25
        XCTAssertThrowsError(try ControllerProfileLibraryCodec.decode(JSONSerialization.data(withJSONObject: json)))
        scope.payload = "LT:1.0,X360RS"
        XCTAssertEqual(try object(ControllerProfileLibraryCodec.encode(library([scope])))["version"] as? Int, 25)
    }
    func testTransformValidationRejectsNonStickOutputsAndEnabledNonStickAlternate() throws {
        for output in [ButtonAimOutput.mouse, .gameMouse, .dpad] {
            for feature in [control(invertX: true), control(mapping: .verticalToHorizontal)] {
                var c = feature; c.buttonAim.tuning.output = output
                XCTAssertThrowsError(try c.validate())
                c = feature; c.buttonAim.alternate.enabled = true; c.buttonAim.alternate.payload = "X360A"
                c.buttonAim.alternate.tuning.output = output
                XCTAssertThrowsError(try c.validate())
                c.buttonAim.alternate.enabled = false; XCTAssertNoThrow(try c.validate())
            }
        }
    }
    func testPresetOnlyNativeLibraryAndStandalonePresetAdvertiseRequiredVersions() throws {
        for c in [control(mapping: .verticalToHorizontal), control(invertX: true)] {
            let preset = try SettingsPreset.capture(c, category: .buttonAim, name: "Steering", at: 0)
            let presets = SettingsPresetLibrary(entries: [preset]), presetBytes = try SettingsPresetLibraryCodec.encode(presets)
            XCTAssertEqual(try SettingsPresetLibraryCodec.decode(presetBytes), presets)
            var json = try object(presetBytes); XCTAssertEqual(json["version"] as? Int, 5)
            json["version"] = 4
            XCTAssertThrowsError(try SettingsPresetLibraryCodec.decode(JSONSerialization.data(withJSONObject: json)))
            var native = try library([control()]); native.settingsPresets = presets
            let nativeBytes = try ControllerProfileLibraryCodec.encode(native)
            XCTAssertEqual(try ControllerProfileLibraryCodec.decode(nativeBytes), native)
            var embedded = try object(nativeBytes); XCTAssertEqual(embedded["version"] as? Int, 26)
            embedded["version"] = 25
            XCTAssertThrowsError(try ControllerProfileLibraryCodec.decode(JSONSerialization.data(withJSONObject: embedded)))
        }
    }
    func testPresetTuningOnlyCopiesAndResetsTransformsWithoutChangingPayloadOrIdentity() throws {
        let source = control(mapping: .verticalToHorizontal, invertX: true)
        var target = control(payload: "LT:1.0"); let original = target
        try ButtonAimPreset.capture(source).apply(to: &target, scope: .tuningOnly)
        XCTAssertEqual(target.buttonAim.stickInputMapping, .verticalToHorizontal); XCTAssertTrue(target.buttonAim.invertX)
        XCTAssertEqual(target.id, original.id); XCTAssertEqual(target.payload, original.payload)
        try ButtonAimPreset.capture(control()).apply(to: &target, scope: .tuningOnly)
        XCTAssertEqual(target.buttonAim.stickInputMapping, .standard); XCTAssertFalse(target.buttonAim.invertX)
        try ButtonAimPreset.capture(source).apply(to: &target, scope: .complete)
        XCTAssertEqual(target.buttonAim, source.buttonAim); XCTAssertEqual(target.payload, source.payload)
    }
    func testAndroidImportDefaultsAndEditedExportCannotSilentlyDropEitherTransform() throws {
        let raw = Data(#"{"formatVersion":17,"homePageId":"p","pages":[{"id":"p","name":"Drive","controls":[{"id":"a","name":"Steer","type":"BUTTON","x":20,"y":30,"w":40,"h":180,"payload":"RT:1.0","buttonAimEnabled":true,"buttonAimOutput":"LEFT_STICK","future":{"keep":123}}]}]}"#.utf8)
        let document = try AndroidProfileDocument.parse(raw)
        let plan = try AndroidProfileImportPlan.prepare(document, archiveID: UUID())
        let original = plan.profiles[0].profile, source = original.androidSources[0]
        XCTAssertFalse(original.controls[0].buttonAim.hasStickInputTransform)
        XCTAssertEqual(AndroidEditedExportPreview.prepare(profile: original, original: document, source: source).data, raw)
        for mapping in [false, true] {
            var changed = original
            changed.controls[0].buttonAim.tuning.output = .leftStick
            if mapping { changed.controls[0].buttonAim.stickInputMapping = .verticalToHorizontal }
            else { changed.controls[0].buttonAim.invertX = true }
            let blocked = AndroidEditedExportPreview.prepare(profile: changed, original: document, source: source)
            XCTAssertNil(blocked.data); XCTAssertFalse(blocked.canExport)
            XCTAssertTrue(blocked.diagnostics.contains { $0.severity == .blocked && $0.message.contains("steering input mapping") })
            XCTAssertEqual(document.originalData, raw)
        }
    }
}
