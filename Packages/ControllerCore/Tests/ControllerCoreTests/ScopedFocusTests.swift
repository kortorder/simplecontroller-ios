import XCTest
@testable import ControllerCore

final class ScopedFocusTests: XCTestCase {
    private let scope = ProfileControl(name: "Scope", buttonBehavior: .init(holdMilliseconds: 1000),
        payload: "LT:0.75,X360RS(D200)(U200)", buttonAim: .init(enabled: true,
        tuning: .init(output: .rightStick, fullDisplacement: 24, deadzone: 2)), holdToLatchAimEnabled: true)
    private let pair: Set<PadButton> = [.leftTrigger,.leftStick,.rightStick]
    private let camera: Set<PadButton> = [.leftTrigger,.rightStick]
    private func point(_ dx: Double = 0) -> ButtonPointerSample {
        .init(x:22+dx,y:22,width:44,height:44)
    }
    private func profile() throws -> ControllerProfile {
        let p = ProfilePlacement(id:scope.id,position:.init(x:0.5,y:0.5))
        var layout = try ControllerProfile(controls:[scope],portrait:[p],landscape:[p])
        try layout.addPage(name:"Drive")
        return layout
    }
    private func down(_ e: inout ProfileInputEngine,_ t: Double) throws {
        try e.beginButton(contact:1,control:scope.id,sample:point(),at:t)
    }
    private func tap(_ e: inout ProfileInputEngine,_ t: Double) throws {
        try down(&e,t)
        try e.endButton(contact:1,finalSamples:[point()],at:t+0.05)
    }
    private func lock() throws -> ProfileInputEngine {
        var e = try ProfileInputEngine(profile:profile(),startTriggerAimOnTouch:true)
        try down(&e,0)
        XCTAssertEqual(e.practiceState.leftTrigger,0.75)
        try e.end(contact:1,at:1)
        XCTAssertTrue(e.latchedControls.contains(scope.id))
        XCTAssertEqual(e.buttonAimStates[scope.id],.focusPaused)
        XCTAssertEqual(e.state.buttons,[.leftTrigger])
        XCTAssertEqual(try XCTUnwrap(e.nextDeadline),1.2,accuracy:1e-8)
        return e
    }
    private func settled() throws -> ProfileInputEngine {
        var e = try lock()
        try e.tick(at:1.2)
        XCTAssertEqual(e.state.buttons,camera)
        try e.tick(at:1.4)
        XCTAssertEqual(e.state.buttons,[.leftTrigger])
        XCTAssertNil(e.nextDeadline)
        return e
    }
    func testOnlyExactScopePresetReceivesThisGesture() {
        XCTAssertTrue(scope.togglesFocusWhileScoped)
        XCTAssertFalse(scope.togglesFocusOnTap)
        var control = scope
        control.payload = "X360RS(D200)(U200),LT:1.0"
        XCTAssertTrue(control.togglesFocusWhileScoped)
        for payload in ["LT:1.0","LT:1.0,X360RS","LT:1.0,X360RS(U200)",
                        "LT:1.0,X360RS(D100)(U200)","LT:1.0,X360RS(D200)(U100)",
                        "LT:1.0,X360LS(D200)(U200)","LT:1.0,X360LS,X360RS",
                        "RT:1.0,X360RS(D200)(U200)","LT:1.0,X360RS(D200)(U200),X360A"] {
            control.payload = payload
            XCTAssertFalse(control.togglesFocusWhileScoped,payload)
        }
        control = scope
        control.holdToLatchAimEnabled = false
        XCTAssertFalse(control.togglesFocusWhileScoped)
    }
    func testAlternatesFocusWithOneFreshPairAndNoNewScopeClick() throws {
        var e = try settled()
        for (idx,t) in [2.0,3.0,4.0,5.0].enumerated() {
            try tap(&e,t)
            XCTAssertEqual(try XCTUnwrap(e.nextDeadline),t+0.4,accuracy:1e-8)
            try e.tick(at:t+0.399)
            XCTAssertEqual(e.state.buttons,[.leftTrigger])
            try e.tick(at:t+0.4)
            XCTAssertEqual(e.state.buttons,pair)
            XCTAssertEqual(e.buttonAimStates[scope.id],idx.isMultiple(of:2) ? .latchReady : .focusPaused)
            XCTAssertEqual(e.practiceState.leftTrigger,0.75)
            try e.tick(at:t+0.549)
            XCTAssertEqual(e.state.buttons,pair)
            try e.tick(at:t+0.55)
            XCTAssertEqual(e.state.buttons,[.leftTrigger])
            XCTAssertTrue(e.latchedControls.contains(scope.id))
            XCTAssertNil(e.nextDeadline)
        }
    }
    func testEarlyFocusWaitsForAnObservedReleaseDespiteLateTimers() throws {
        for (start,end) in [(1.2,1.4),(1.2,1.55),(1.6,1.8)] {
            var e = try lock()
            try tap(&e,1.02)
            XCTAssertEqual(try XCTUnwrap(e.nextDeadline),1.2,accuracy:1e-8)
            try e.tick(at:start)
            XCTAssertEqual(e.state.buttons,camera)
            try e.tick(at:start+0.199)
            XCTAssertEqual(e.state.buttons,camera)
            try e.tick(at:end)
            XCTAssertEqual(e.state.buttons,[.leftTrigger])
            XCTAssertEqual(try XCTUnwrap(e.nextDeadline),end+0.1,accuracy:1e-8)
            try e.tick(at:end+0.099)
            XCTAssertEqual(e.state.buttons,[.leftTrigger])
            try e.tick(at:end+0.1)
            XCTAssertEqual(e.state.buttons,pair)
            try e.tick(at:end+0.25)
            XCTAssertEqual(e.state.buttons,[.leftTrigger])
            XCTAssertNil(e.nextDeadline)
        }
    }
    func testDoubleTapFromEitherModeExitsAndFreshLockStartsWithoutFocus() throws {
        for withFocus in [true,false] {
            var e = try settled()
            if withFocus { try tap(&e,2); try e.tick(at:2.4); try e.tick(at:2.55) }
            try tap(&e,3)
            try down(&e,3.39)
            try e.tick(at:3.41)
            XCTAssertEqual(e.state.buttons,[.leftTrigger])
            try e.end(contact:1,at:3.46)
            XCTAssertEqual(e.practiceState,.neutral)
            XCTAssertNil(e.nextDeadline)
            try down(&e,4)
            try e.end(contact:1,at:5)
            XCTAssertEqual(e.buttonAimStates[scope.id],.focusPaused)
            try e.tick(at:5.2)
            XCTAssertEqual(e.state.buttons,camera)
        }
    }
    func testCameraMovementDuringFocusAndDragCorrectionsNeverToggle() throws {
        var e = try settled()
        try tap(&e,2)
        try e.tick(at:2.4)
        try down(&e,2.43)
        try e.moveButtonBatch(contact:1,samples:[point(13)],at:2.46)
        XCTAssertEqual(e.state.buttons,pair)
        XCTAssertEqual(e.state.rightStick.x,0.5,accuracy:1e-8)
        try e.tick(at:2.55)
        XCTAssertEqual(e.state.buttons,[.leftTrigger])
        XCTAssertEqual(e.state.rightStick.x,0.5,accuracy:1e-8)
        try e.endButton(contact:1,finalSamples:[point()],at:2.58)
        XCTAssertEqual(e.state.rightStick,.zero)
        XCTAssertNil(e.nextDeadline)
        XCTAssertEqual(e.buttonAimStates[scope.id],.latchReady)
    }
    func testCleanupWhileWaitingForScopeGapOrFocusCannotReengage() throws {
        let p = try profile()
        for time in [1.1,1.2,1.4,1.5] {
            for action in 0...3 {
                var e = try ProfileInputEngine(profile:p,startTriggerAimOnTouch:true)
                try down(&e,0)
                try e.end(contact:1,at:1)
                try tap(&e,1.02)
                for t in [1.2,1.4,1.5] where time >= t { try e.tick(at:t) }
                switch action {
                case 0: e.releaseAll()
                case 1: e.releaseControls([scope.id])
                case 2: _ = try e.selectPage(p.pages[1].id,at:time)
                default: try e.apply(profile:p)
                }
                try e.tick(at:5)
                XCTAssertEqual(e.practiceState,.neutral)
                XCTAssertNil(e.nextDeadline)
            }
        }
    }
}
