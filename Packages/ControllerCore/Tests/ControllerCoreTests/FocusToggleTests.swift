import XCTest
@testable import ControllerCore

final class FocusToggleTests: XCTestCase {
    private func focus(_ payload: String = "LT:1.0,X360RS,X360LS") -> ProfileControl {
        ProfileControl(name: "Renamed", buttonBehavior: .init(holdMilliseconds: 1000),
            payload: payload, buttonAim: .init(enabled: true, tuning: .init(
                output: .rightStick, fullDisplacement: 24, deadzone: 2)), holdToLatchAimEnabled: true)
    }
    private func profile(_ items: [ProfileControl]) throws -> ControllerProfile {
        let placements = items.map { ProfilePlacement(id: $0.id, position: .init(x: 0.5, y: 0.5)) }
        return try ControllerProfile(controls: items, portrait: placements, landscape: placements)
    }
    private let click: Set<PadButton> = [.leftTrigger, .leftStick, .rightStick]
    private func point(_ x: Double = 0) -> ButtonPointerSample {
        .init(x: 22+x, y: 22, width: 44, height: 44)
    }
    private func down(_ e: inout ProfileInputEngine, _ c: ProfileControl, _ t: Double) throws {
        try e.beginButton(contact: 1, control: c.id, sample: point(), at: t)
    }
    private func tap(_ e: inout ProfileInputEngine, _ c: ProfileControl, _ t: Double) throws {
        try down(&e, c, t)
        try e.endButton(contact: 1, finalSamples: [point()], at: t+0.05)
    }
    private func latch(_ c: ProfileControl, other: [ProfileControl] = [], instant: Bool = true) throws -> ProfileInputEngine {
        var e = try ProfileInputEngine(profile: profile([c]+other), startTriggerAimOnTouch: instant)
        try down(&e, c, 0)
        try e.tick(at: 1)
        try e.end(contact: 1, at: 1.1)
        XCTAssertEqual(e.state.buttons, click)
        return e
    }

    func testRecognizesOnlyImmediateLTAndBothHeldClicks() {
        XCTAssertTrue(focus().togglesFocusOnTap)
        XCTAssertTrue(focus("X360LS,LT:0.5,X360RS").togglesFocusOnTap)
        for payload in ["LT:1.0", "X360LS,X360RS", "LT:1.0,X360RS(D200)(U200)",
                        "LT:1.0,X360RS,X360LS,A", "LT:1.0,X360LS,X360LS", "RT:1.0,X360RS,X360LS",
                        "LT:1.0,X360RS(U100),X360LS"] {
            XCTAssertFalse(focus(payload).togglesFocusOnTap, payload)
        }
        var c = focus()
        c.holdToLatchAimEnabled = false
        XCTAssertFalse(c.togglesFocusOnTap)
    }

    func testEachSingleTapProducesAFreshPairedClickRegardlessOfCurrentFocus() throws {
        let c = focus("X360LS,LT:0.65,X360RS")
        var e = try latch(c)
        XCTAssertEqual(try XCTUnwrap(e.nextDeadline),1.15,accuracy:1e-8)
        try e.tick(at: 1.15)
        XCTAssertEqual(e.state.buttons,[.leftTrigger])
        XCTAssertEqual(e.buttonAimStates[c.id], .latchReady)
        var gameFocus = true
        for t in [2.0,5.0,8.0,11.0] {
            try tap(&e,c,t)
            XCTAssertEqual(try XCTUnwrap(e.nextDeadline), t+0.4, accuracy: 1e-8)
            try e.tick(at: t+0.399)
            XCTAssertEqual(e.state.buttons,[.leftTrigger])
            try e.tick(at: t+0.4)
            XCTAssertEqual(e.state.buttons,click)
            gameFocus.toggle()
            XCTAssertEqual(e.buttonAimStates[c.id], gameFocus ? .latchReady : .focusPaused)
            XCTAssertEqual(e.practiceState.leftTrigger, 0.65)
            XCTAssertEqual(e.latchedControls, [c.id])
            XCTAssertEqual(try XCTUnwrap(e.nextDeadline), t+0.55, accuracy: 1e-8)
            try e.tick(at: t+0.549)
            XCTAssertEqual(e.state.buttons,click)
            try e.tick(at: t+0.55)
            XCTAssertEqual(e.state.buttons,[.leftTrigger])
            try e.tick(at: t+2.5)
            XCTAssertEqual(e.state.buttons,[.leftTrigger])
            XCTAssertEqual(e.buttonAimStates[c.id],gameFocus ? .latchReady : .focusPaused)
            XCTAssertEqual(e.practiceState.leftTrigger,0.65)
            XCTAssertNil(e.nextDeadline)
        }
    }

    func testDoubleTapExitsFromEitherStateAndNextHoldAlwaysStartsBoth() throws {
        let c = focus()
        for t in [3.15,3.399,3.40] {
            for pause in [true,false] {
                var e = try latch(c)
                if pause {
                    try tap(&e,c,2)
                    try e.tick(at: 2.4)
                }
                try tap(&e,c,3)
                try down(&e,c,t)
                try e.tick(at: t+0.08)
                XCTAssertNil(e.nextDeadline)
                XCTAssertEqual(e.state.buttons,[.leftTrigger])
                XCTAssertEqual(e.buttonAimStates[c.id],pause ? .focusPaused : .latchReady)
                try e.end(contact: 1, at: t+0.12)
                try e.tick(at: 5)
                XCTAssertEqual(e.practiceState, .neutral)
                XCTAssertTrue(e.latchedControls.isEmpty)
                try down(&e,c,6)
                XCTAssertEqual(e.state.buttons,[.leftTrigger])
                try e.end(contact: 1, at: 7.01)
                XCTAssertEqual(e.buttonAimStates[c.id],.latchReady)
                XCTAssertEqual(e.state.buttons,click)
            }
        }
    }

    func testDragWhilePausedKeepsFocusOffWhileCameraFollows() throws {
        let c = focus()
        var e = try latch(c)
        try tap(&e,c,2)
        try e.tick(at: 2.4)
        try down(&e,c,3)
        try e.moveButtonBatch(contact: 1, samples: [point(13)], at: 3.05)
        XCTAssertEqual(e.state.rightStick.x, 0.5, accuracy: 1e-8)
        XCTAssertEqual(e.state.buttons, [.leftTrigger])
        XCTAssertEqual(e.buttonAimStates[c.id],.focusPaused)
        try e.tick(at: 4.1)
        try e.end(contact: 1, at: 4.15)
        XCTAssertEqual(e.state.rightStick,.zero)
        XCTAssertEqual(e.state.buttons,[.leftTrigger])
        XCTAssertEqual(e.buttonAimStates[c.id],.focusPaused)
        XCTAssertNil(e.nextDeadline)
    }

    func testDragAndReturningToOriginNeverToggleOrUnlock() throws {
        let c = focus()
        var e = try latch(c)
        try down(&e,c,2)
        try e.endButton(contact: 1, finalSamples: [point(7),point()], at: 2.05)
        XCTAssertNil(e.nextDeadline)
        try tap(&e,c,3)
        try down(&e,c,3.25)
        try e.moveButtonBatch(contact: 1, samples: [point(13)], at: 3.28)
        try e.tick(at: 3.4)
        XCTAssertEqual(e.state.rightStick.x, 0.5, accuracy: 1e-8)
        XCTAssertEqual(e.state.buttons, [.leftTrigger])
        try e.end(contact: 1, at: 3.42)
        XCTAssertEqual(e.state.buttons, [.leftTrigger])
        XCTAssertNil(e.nextDeadline)
    }

    func testClickReleasePreservesFiringAndIndependentStickClick() throws {
        let c = focus(), other = ProfileControl(payload: "RT:1.0,X360RS")
        var e = try latch(c, other: [other])
        try tap(&e,c,2)
        try e.begin(contact:2, control:other.id, at:2.1)
        try e.tick(at:2.4)
        XCTAssertEqual(e.state.buttons,click.union([.rightTrigger]))
        try e.tick(at:2.55)
        XCTAssertEqual(e.state.buttons,[.leftTrigger,.rightTrigger,.rightStick])
        try e.end(contact:2, at:2.65)
        XCTAssertEqual(e.state.buttons,[.leftTrigger])
        try tap(&e,c,3)
        try e.tick(at:3.4)
        XCTAssertEqual(e.state.buttons,click)
    }

    func testLateTimersStillStartOneFullClickOnTheObservedFrame() throws {
        let c = focus()
        var e = try ProfileInputEngine(profile:profile([c]),startTriggerAimOnTouch:true)
        try down(&e,c,0)
        try e.end(contact:1, at:1.6)
        XCTAssertEqual(e.state.buttons,click)
        XCTAssertEqual(try XCTUnwrap(e.nextDeadline),1.75,accuracy:1e-8)
        try tap(&e,c,2)
        try e.tick(at:3.2)
        XCTAssertEqual(e.state.buttons,click)
        XCTAssertEqual(try XCTUnwrap(e.nextDeadline),3.35,accuracy:1e-8)
        try e.tick(at:3.35)
        XCTAssertEqual(e.state.buttons,[.leftTrigger])
        XCTAssertNil(e.nextDeadline)
        try e.tick(at:30)
        XCTAssertEqual(e.state.buttons,[.leftTrigger])
        XCTAssertEqual(e.buttonAimStates[c.id],.focusPaused)
    }

    func testClickAndAimDoNotInterfereDuringCameraMovement() throws {
        let c = focus()
        var e = try latch(c)
        try tap(&e,c,2)
        try e.tick(at:2.4)
        try down(&e,c,2.41)
        try e.moveButtonBatch(contact:1,samples:[point(13)],at:2.44)
        XCTAssertEqual(e.state.buttons,click)
        XCTAssertEqual(e.state.rightStick.x,0.5,accuracy:1e-8)
        try e.tick(at:2.55)
        XCTAssertEqual(e.state.buttons,[.leftTrigger])
        XCTAssertEqual(e.state.rightStick.x,0.5,accuracy:1e-8)
        try e.end(contact:1,at:2.56)
        XCTAssertEqual(e.state.rightStick,.zero)
        XCTAssertNil(e.nextDeadline)
    }

    func testNoToggleAfterStopPageChangeOrProfileChange() throws {
        let c = focus()
        var p = try profile([c])
        try p.addPage(name: "Drive")
        for time in [2.2,2.41] {
            for action in 0...4 {
                var e = try ProfileInputEngine(profile: p, startTriggerAimOnTouch: true)
                try down(&e,c,0)
                try e.end(contact: 1, at: 1.1)
                try tap(&e,c,2)
                try e.tick(at: time)
                switch action {
                case 0: e.releaseAll()
                case 1: e.releaseControls([c.id])
                case 2: _ = try e.selectPage(p.pages[1].id, at: time)
                case 3: try e.apply(profile: p)
                default: try e.activate(c.id, at: time)
                }
                try e.tick(at: 4)
                XCTAssertNil(e.nextDeadline)
                XCTAssertEqual(e.practiceState,.neutral)
            }
        }
    }

    func testLegacyGestureAndShortUnlockedTapStayUnchanged() throws {
        let c = focus()
        var e = try latch(c,instant:false)
        try tap(&e,c,2)
        XCTAssertNil(e.nextDeadline)
        try e.tick(at: 2.4)
        XCTAssertEqual(e.state.buttons,click)
        var direct = try ProfileInputEngine(profile: profile([c]),startTriggerAimOnTouch:true)
        try tap(&direct,c,0)
        XCTAssertNil(direct.nextDeadline)
        try direct.tick(at: 0.4)
        XCTAssertEqual(direct.practiceState,.neutral)
    }
}
