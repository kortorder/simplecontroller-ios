import Foundation
import XCTest
@testable import ControllerCore

final class AndroidGestureExportTests: XCTestCase {
    private func fixture() throws -> (AndroidProfileDocument, ControllerProfile) {
        let raw = #"""
        { "fileType":"simplecontroller-profile","transferVersion":1,"profileName":"Gesture copy",
          "profile":{"formatVersion":18,"aimStartBoostPercent":12,"homePageId":"p","swipeMode":"BUTTONS",
            "pages":[{"id":"p","name":"Walk","controls":[
              {"id":"face","type":"BUTTON","name":"A","x":10,"y":20,"w":70,"h":70,"payload":"X360A",
               "holdToggle":true,"holdDurationMs":950,"holdFiresImmediately":true,"tripleTapRepeatEnabled":true,"future":9007199254740993},
              {"id":"aim","type":"BUTTON","name":"Aim","x":85,"y":20,"w":70,"h":70,"payload":"LT:1.0",
               "buttonAimEnabled":true,"buttonAimOutput":"RIGHT_STICK","holdToLatchAimEnabled":true},
              {"id":"drive","type":"BUTTON","name":"Drive","x":10,"y":100,"w":145,"h":90,"payload":"RT:1.0",
               "buttonAimEnabled":true,"buttonAimOutput":"LEFT_STICK","buttonAimStickInputMapping":"DRIVE_AND_BRAKE",
               "buttonAimNitroPayload":"X360LS"},
              {"id":"stick","type":"STICK","name":"Move","x":10,"y":200,"w":160,"h":160,"payload":"STICK_L",
               "stickPlusMode":true,"stickPlusEdgeRearmHysteresis":0.08,"rightSuperBoostCommand":"AUTO_CENTER_TOGGLE"},
              {"id":"pick","type":"BUTTON","name":"Pick","x":180,"y":200,"w":70,"h":70,"payload":"X360LB",
               "centerLeftStickBeforePress":true},
              {"id":"tap","type":"BUTTON","name":"Focus","x":180,"y":280,"w":70,"h":70,"payload":"X360LS,X360RS",
               "tapToHoldEnabled":true}
            ]}]
          }
        }
        """#
        let document = try AndroidProfileDocument.parse(Data(raw.utf8))
        return (document, try imported(document))
    }

    private func imported(_ document: AndroidProfileDocument) throws -> ControllerProfile {
        let plan = try AndroidProfileImportPlan.prepare(document, archiveID: UUID())
        guard plan.convertedControlCount == 6 else {
            throw AndroidArchiveError(plan.issues.map(\.message).joined(separator: " | "))
        }
        return try XCTUnwrap(plan.profiles.first?.profile)
    }

    private func preview(_ profile: ControllerProfile, _ original: AndroidProfileDocument) -> AndroidEditedExportPreview {
        .prepare(profile: profile, original: original, source: profile.androidSources[0])
    }

    private func exported(_ profile: ControllerProfile, _ original: AndroidProfileDocument) throws -> AndroidProfileDocument {
        let result = preview(profile, original)
        return try AndroidProfileDocument.parse(XCTUnwrap(result.data, result.diagnostics.map(\.message).joined(separator: " | ")))
    }

    func testOriginalBytesAndUnrelatedEditsKeepGestureDataAndFutureFields() throws {
        let (original, initial) = try fixture()
        let untouched = preview(initial, original)
        XCTAssertTrue(untouched.isUnchanged)
        XCTAssertEqual(untouched.data, original.originalData)
        var edited = initial
        edited.name = "Renamed"
        let result = try exported(edited, original)
        XCTAssertEqual(result.profiles[0].value, original.profiles[0].value)
        XCTAssertEqual(result.profiles[0].name, "Renamed")
    }

    func testEditAndReopenGestureChoicesWithoutResettingAimPreferenceOrOtherFields() throws {
        let (original, initial) = try fixture()
        var edited = initial
        edited.swipeMode = .controls
        edited.controls[0].repeatGesture = .doubleTap
        edited.controls[0].holdFiresImmediately = false
        edited.controls[1].payload = "LT:1.0,X360RSC(D200)(U200)"
        edited.controls[2].buttonAim.nitroPayload = "X360RSC"
        edited.controls[3].stickPlusEdgeRearmHysteresis = 0.14
        edited.controls[4].centerLeftStickBeforePress = false
        edited.controls[5].tapToHoldEnabled = false
        let result = try exported(edited, original)
        XCTAssertEqual(result.profiles[0].formatVersion, 18)
        XCTAssertEqual(result.profiles[0].value["aimStartBoostPercent"], .number(.init("12")))
        let output = result.profiles[0].pages[0].controls
        XCTAssertEqual(output[0].value["future"], original.profiles[0].pages[0].controls[0].value["future"])
        XCTAssertEqual(output[0].value["tripleTapRepeatEnabled"], .bool(false))
        XCTAssertEqual(output[0].value["doubleTapRepeatEnabled"], .bool(true))
        XCTAssertEqual(output[0].value["holdFiresImmediately"], .bool(false))
        XCTAssertFalse(output[1].payload.contains("X360RSC"))
        XCTAssertEqual(output[2].value["buttonAimNitroPayload"], .string("X360RS"))
        XCTAssertEqual(output[3].value["rightSuperBoostCommand"], .string("AUTO_CENTER_TOGGLE"))
        let copy = try imported(result)
        XCTAssertEqual(copy.swipeMode, .controls)
        XCTAssertEqual(copy.controls[0].repeatGesture, .doubleTap)
        XCTAssertTrue(copy.controls[1].togglesFocusWhileScoped)
        XCTAssertEqual(copy.controls[3].stickPlusEdgeRearmHysteresis, 0.14)
        XCTAssertFalse(copy.controls[4].centerLeftStickBeforePress)
        XCTAssertFalse(copy.controls[5].tapToHoldEnabled)
    }

    func testClearDriveNitroLatchAndStickRearmThenReopenWithVerticalSteering() throws {
        let (original, initial) = try fixture()
        var edited = initial
        edited.controls[1].holdToLatchAimEnabled = false
        edited.controls[2].buttonAim.stickInputMapping = .verticalToHorizontal
        edited.controls[2].buttonAim.invertX = true
        edited.controls[2].buttonAim.nitroPayload = ""
        edited.controls[3].stickPlusEdgeRearmHysteresis = nil
        let result = try exported(edited, original)
        let drive = result.profiles[0].pages[0].controls[2].value
        XCTAssertEqual(drive["buttonAimStickInputMapping"], .string("VERTICAL_TO_HORIZONTAL"))
        XCTAssertEqual(drive["buttonAimInvertX"], .bool(true))
        XCTAssertEqual(drive["buttonAimNitroPayload"], .string(""))
        let copy = try imported(result)
        XCTAssertFalse(copy.controls[1].holdToLatchAimEnabled)
        XCTAssertEqual(copy.controls[2].buttonAim.stickInputMapping, .verticalToHorizontal)
        XCTAssertNil(copy.controls[3].stickPlusEdgeRearmHysteresis)
    }

    func testSwipeSupportDoesNotPermitDroppingTurbo() throws {
        let (original, initial) = try fixture()
        var edited = initial
        edited.swipeMode = .off
        edited.turboEnabled = true
        let result = preview(edited, original)
        XCTAssertFalse(result.canExport)
        XCTAssertTrue(result.diagnostics.contains { $0.severity == .blocked && $0.message.contains("Turbo") })
    }
}
