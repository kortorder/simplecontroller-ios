import Foundation

/// A latched aim may sustain plain outputs and click a digital button once when activated.
/// The click timeline belongs to that activation, not to later aiming contacts.
enum HoldToLatchAimPayload {
    static func usesTimedActivation(_ program: ControllerPayloadProgram) -> Bool {
        program.hasModifiers
    }

    static func validate(_ program: ControllerPayloadProgram) throws {
        let error = ControllerPayloadError("Hold to keep aiming needs a plain held output. Optional controller clicks may use U with D only; remove other timing modifiers and do not also hold a clicked button.")
        guard !program.steps.isEmpty, program.steps.count == program.modifiers.count else { throw error }
        var hasHeldOutput = false
        var heldTargets: Set<ControllerControlID> = []
        var clickedTargets: Set<ControllerControlID> = []
        for (step, timing) in zip(program.steps, program.modifiers) {
            if timing.isModified {
                guard case let .digital(target) = step,
                      timing.pressDurationMilliseconds != nil,
                      timing.timing == nil, timing.repeatMilliseconds == nil,
                      timing.holdReleaseMilliseconds == nil else { throw error }
                clickedTargets.insert(target)
            } else {
                switch step {
                case let .digital(target): heldTargets.insert(target)
                case .keyDown, .mouseDown: break
                case let .triggerPressure(channel, amount):
                    guard amount > 0 else { throw error }
                    heldTargets.insert(channel == .left ? .leftTrigger : .rightTrigger)
                default: throw error
                }
                hasHeldOutput = true
            }
        }
        guard hasHeldOutput, heldTargets.isDisjoint(with: clickedTargets) else { throw error }
    }
}
