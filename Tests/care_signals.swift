import Foundation
@testable import FocusGarden

/// Synthetic inputs exercise the same thresholds as the desktop observer.
/// No artificial load, disk writes or model/agent calls.
@main struct CareSignals {
    static func main() {
        var state = CareState()
        var input = CareReadings(memory: .normal, heat: .normal, busy: 0.95, freeGB: 45)
        @discardableResult func step(_ second: Double, tick: Bool = true, disk: Bool = false) -> Bool {
            state.observe(input, at: second, cpuTick: tick, diskTick: disk)
        }
        for i in 1...5 {
            precondition(!step(Double(15 * i)))
            precondition(!step(Double(15 * i + 1), tick: false))
        }
        precondition(!state.active && step(90) && state.priority == .cpu)
        input.busy = 0.8
        precondition(!step(105) && state.reasons.contains(.cpu))
        input.busy = 0.65
        precondition(!step(120) && state.recovery == 120)
        input.heat = .critical
        precondition(step(125, tick: false) && state.priority == .hot && state.recovery == nil)
        precondition(!step(126, tick: false))
        input.heat = .normal
        // Recovery now requires uninterrupted observations, including the
        // intermediate 15 s ticks in these accelerated one-minute scenarios.
        step(130)
        for t in [145,160,175] { precondition(!step(Double(t)) && state.active) }
        precondition(!step(189) && state.active)
        precondition(!step(190) && !state.active)
        input.heat = .warning
        precondition(!step(250) && state.active, "Cooldown suppresses a bubble, not the status")
        input.heat = .normal
        step(251)
        for t in [266,281,296] { precondition(!step(Double(t)) && state.active) }
        precondition(!step(311) && !state.active)
        input.memory = .warning
        precondition(!step(1100) && !step(1159) && !state.active)
        precondition(step(1160) && state.priority == .memory)
        input.memory = .normal
        step(1165)
        input.memory = .warning
        precondition(!step(1224) && state.active && state.recovery == nil)
        precondition(!step(1284) && state.reasons.contains(.memory), "A rebound in the last second keeps the same incident")
        input.memory = nil
        precondition(!step(1299) && state.reasons.contains(.memory), "Unavailable isn't a recovery")
        state = CareState()
        input.memory = .critical
        precondition(step(1, tick: false) && state.priority == .memory)
        input.memory = .normal
        state = CareState()
        input.freeGB = 9.9
        precondition(state.shouldCheckDisk(at: 0))
        precondition(!step(0, disk: true) && !state.shouldCheckDisk(at: 59))
        precondition(!step(45) && !state.active)
        precondition(state.shouldCheckDisk(at: 60) && step(60, disk: true) && state.priority == .space)
        input.freeGB = 14.9
        precondition(!step(120, disk: true) && state.recovery == nil)
        input.freeGB = 15
        precondition(!step(180, disk: true) && state.recovery == 180)
        for t in [195,210,225] { precondition(!step(Double(t)) && state.active) }
        step(240)
        precondition(!state.active)
        state = CareState()
        input.memory = .critical
        precondition(step(0))
        input.memory = .normal
        precondition(!step(1) && state.recovery == 1)
        precondition(!step(61) && state.active && state.recovery == 61, "A missing minute is not a healthy minute")
        for t in [76,91,106] { precondition(!step(Double(t)) && state.active) }
        precondition(!step(121) && !state.active)
        state = CareState()
        input.busy = 0.99
        for second in [15, 30, 45, 60, 75, 500] { precondition(!step(Double(second))) }
        precondition(!state.active)
        print("PASS local care: six CPU ticks, memory delay, thermal escalation, cooldown, disk hysteresis, recovery, missing samples")
    }
}
