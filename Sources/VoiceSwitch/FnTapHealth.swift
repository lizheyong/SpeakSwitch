import Foundation

/// Compare physical Fn gestures with delivered Fn events. A missing gesture
/// requests reconnection; it never substitutes a synthetic dictation gesture.
struct FnTapHealth {
    private var generation = 0
    private var previousGeneration = 0
    private var receivedDown = false
    private var physicalDown = false
    private var missingSince: TimeInterval?
    private var missingGeneration = 0
    private var attemptedForPress = false

    mutating func received(isDown: Bool) {
        if isDown {
            generation += 1
            missingSince = nil
        }
        receivedDown = isDown
    }

    mutating func sample(isDown: Bool, now: TimeInterval) -> Bool {
        if isDown && !physicalDown {
            attemptedForPress = false
            if !receivedDown && generation == previousGeneration {
                missingSince = now
                missingGeneration = generation
            }
        }
        physicalDown = isDown
        previousGeneration = generation
        // Allow an in-flight event to arrive after the hardware state changes.
        guard !attemptedForPress, let since = missingSince,
              generation == missingGeneration, now - since >= 0.15 else { return false }
        missingSince = nil
        attemptedForPress = true
        return true
    }
}
