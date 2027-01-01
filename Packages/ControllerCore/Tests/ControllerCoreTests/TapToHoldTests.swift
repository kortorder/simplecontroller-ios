import Foundation
import XCTest
@testable import ControllerCore

final class TapToHoldTests: XCTestCase {
    private func profile(_ controls: [ProfileControl]) throws -> ControllerProfile {
        let placements = controls.map { ProfilePlacement(id: $0.id, position: .init(x: 0.5, y: 0.5)) }
        return try ControllerProfile(controls: controls, portrait: placements, landscape: placements)
    }
    private let focus = ProfileControl(actions: [.leftStickClick, .rightStickClick], tapToHoldEnabled: true)
    private let run = ProfileControl(payload: "X360LS", tapToHoldEnabled: true)
    private let click = ProfileControl(payload: "X360RS", tapToHoldEnabled: true)

    func testImmediateContactDoesNotDependOnDurationOrGlobalOptions() throws {
        for turbo in [false,true] {
            for global in [false,true] {
                var layout = try profile([focus,run,click])
                layout.turboEnabled = turbo
                layout.globalHoldEnabled = global
                var e = try ProfileInputEngine(profile:layout)
                try e.begin(contact:1,control:focus.id,at:0)
                XCTAssertEqual(e.latchedControls,[focus.id])
                XCTAssertEqual(e.state.buttons,[.leftStick,.rightStick])
                XCTAssertNil(e.pendingHoldDeadline)
                try e.end(contact:1,at:0.001)
                for t in [0.02,0.05,0.18,0.5,5] {
                    try e.tick(at:t)
                    XCTAssertEqual(e.state.buttons,[.leftStick,.rightStick])
                }
                try e.begin(contact:1,control:focus.id,at:6)
                XCTAssertTrue(e.state.isNeutral)
                try e.end(contact:1,at:9)
                XCTAssertTrue(e.latchedControls.isEmpty)
            }
        }
    }
    func testOverlappingOwnersAndStop() throws {
        var e=try ProfileInputEngine(profile:profile([focus,run,click]))
        for (index,c) in [run,focus,click,focus].enumerated() {
            try e.begin(contact:1,control:c.id,at:Double(index))
            try e.end(contact:1,at:Double(index)+0.01)
        }
        XCTAssertEqual(e.latchedControls,[run.id,click.id])
        XCTAssertEqual(e.state.buttons,[.leftStick,.rightStick])
        try e.activate(run.id,at:4)
        XCTAssertEqual(e.state.buttons,[.rightStick])
        e.releaseAll()
        XCTAssertTrue(e.latchedControls.isEmpty)
        XCTAssertTrue(e.state.isNeutral)
    }
    func testMultipleTouchesAndCancellation() throws {
        var e=try ProfileInputEngine(profile:profile([run]))
        try e.begin(contact:1,control:run.id,at:0)
        try e.begin(contact:2,control:run.id,at:0.01)
        try e.end(contact:1,at:0.02)
        XCTAssertEqual(e.state.buttons,[.leftStick])
        try e.cancel(contact:2,at:0.03)
        XCTAssertTrue(e.state.isNeutral)
        try e.tick(at:10)
        XCTAssertTrue(e.latchedControls.isEmpty)
    }
    func testSeparateModesAndWireCompatibility() throws {
        for incompatible in [
            ProfileControl(actions:[.a],buttonBehavior:.init(holdToggle:true),tapToHoldEnabled:true),
            ProfileControl(actions:[.a],autoTapEnabled:true,tapToHoldEnabled:true),
            ProfileControl(payload:"X360LS(U150)",tapToHoldEnabled:true),
            ProfileControl(actions:[.a],macroModeEnabled:true,tapToHoldEnabled:true),
            ProfileControl(actions:[.a],doubleTapRepeatEnabled:true,tapToHoldEnabled:true)
        ] { XCTAssertThrowsError(try incompatible.validate()) }
        for enabled in [false,true] {
            var c = focus
            c.tapToHoldEnabled = enabled
            let layout=try profile([c])
            let lib=try ControllerProfileLibrary(activeProfileID:layout.id,profiles:[layout])
            let bytes=try ControllerProfileLibraryCodec.encode(lib)
            XCTAssertEqual(try ControllerProfileLibraryCodec.decode(bytes),lib)
            var json=try XCTUnwrap(JSONSerialization.jsonObject(with:bytes) as? [String:Any])
            XCTAssertEqual(json["version"] as? Int,enabled ? 28 : 24)
            if enabled {
                json["version"]=27
                let wrong=try JSONSerialization.data(withJSONObject:json)
                XCTAssertThrowsError(try ControllerProfileLibraryCodec.decode(wrong))
            }
        }
    }
}
