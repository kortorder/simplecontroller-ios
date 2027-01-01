import Foundation
import XCTest
@testable import ControllerCore

final class Android18CompatibilityTests: XCTestCase {
    private func file(_ fields: String, version: Int = 18, boost: String = "0", payload: String = "X360A") -> Data {
        Data("""
        {"formatVersion":\(version),"aimStartBoostPercent":\(boost),"homePageId":"p","pages":[
        {"id":"p","name":"Page","controls":[{"id":"a","type":"BUTTON","x":0,"y":0,"w":44,"h":44,
        "payload":"\(payload)"\(fields)}]}]}
        """.utf8)
    }
    func testActiveFeaturesRequire18AndDefaultFieldsStayBackwardCompatible() throws {
        let keys = ["holdFiresImmediately","tapToHoldEnabled","holdToLatchAimEnabled",
                    "doubleTapRepeatEnabled","tripleTapRepeatEnabled","buttonAimInvertX","centerLeftStickBeforePress"]
        for key in keys {
            let enabled = ",\"\(key)\":true"
            XCTAssertThrowsError(try AndroidProfileDocument.parse(file(enabled, version: 17)), key)
            XCTAssertNoThrow(try AndroidProfileDocument.parse(file(enabled)), key)
            XCTAssertNoThrow(try AndroidProfileDocument.parse(file(",\"\(key)\":false", version: 17)))
            XCTAssertThrowsError(try AndroidProfileDocument.parse(file(",\"\(key)\":1")))
        }
        for field in [",\"buttonAimNitroPayload\":\"X360LS\"", ",\"buttonAimStickInputMapping\":\"DRIVE_AND_BRAKE\"",
                      ",\"stickPlusEdgeRearmHysteresis\":0", ",\"rightBoostCommand\":\"AUTO_CENTER_OFF\""] {
            XCTAssertThrowsError(try AndroidProfileDocument.parse(file(field, version: 17)))
            XCTAssertNoThrow(try AndroidProfileDocument.parse(file(field)))
        }
        XCTAssertThrowsError(try AndroidProfileDocument.parse(file("", version: 17, boost: "12")))
        XCTAssertThrowsError(try AndroidProfileDocument.parse(file("", version: 17, payload: "AUTO_CENTER_TOGGLE")))
        for invalid in ["true", "null", "2.5", "-1", "21", "\"5\""] {
            XCTAssertThrowsError(try AndroidProfileDocument.parse(file("", boost: invalid)))
        }
        for invalid in ["true", "-1", "0.2501", "\"0.1\""] {
            XCTAssertThrowsError(try AndroidProfileDocument.parse(file(",\"stickPlusEdgeRearmHysteresis\":\(invalid)")))
        }
    }

    func testImmediateHoldShortTapLockAndReleaseAfterNativeRestore() throws {
        var c = ProfileControl(actions: [.a], buttonBehavior: .init(holdToggle: true, holdMilliseconds: 500))
        c.holdFiresImmediately = true
        let pos = [ProfilePlacement(id: c.id, position: .init(x: 0.5, y: 0.5))]
        let p = try ControllerProfile(controls: [c], portrait: pos, landscape: pos)
        let library = try ControllerProfileLibrary(activeProfileID: p.id, profiles: [p])
        let saved = try ControllerProfileLibraryCodec.encode(library)
        var raw = try XCTUnwrap(JSONSerialization.jsonObject(with: saved) as? [String:Any])
        XCTAssertEqual(raw["version"] as? Int, 30)
        raw["version"] = 29
        XCTAssertThrowsError(try ControllerProfileLibraryCodec.decode(JSONSerialization.data(withJSONObject: raw)))
        let loaded = try ControllerProfileLibraryCodec.decode(saved)
        var engine = try ProfileInputEngine(profile: loaded.activeProfile)
        try engine.begin(contact: 1, control: c.id, at: 0)
        XCTAssertEqual(engine.state.buttons, [.a])
        try engine.end(contact: 1, at: 0.1)
        XCTAssertTrue(engine.state.isNeutral)
        try engine.begin(contact: 2, control: c.id, at: 1)
        try engine.tick(at: 1.5)
        try engine.end(contact: 2, at: 1.6)
        XCTAssertTrue(engine.latchedControls.contains(c.id))
        XCTAssertEqual(engine.state.buttons, [.a])
        try engine.begin(contact: 3, control: c.id, at: 2)
        XCTAssertTrue(engine.state.isNeutral)
        try engine.end(contact: 3, at: 2.9)
        XCTAssertTrue(engine.state.isNeutral)
        XCTAssertTrue(engine.latchedControls.isEmpty)
    }
}
