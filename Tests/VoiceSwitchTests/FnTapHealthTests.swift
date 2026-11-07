import Testing
import VoiceSwitchCore
@testable import VoiceSwitch

struct FnTapHealthTests {
    @Test func healthyHeldGestureNeedsNoReconnect() {
        var health = FnTapHealth()
        health.received(isDown: true)
        for time in [0.0, 0.1, 1.0, 5.0] {
            #expect(health.sample(isDown: true, now: time) == false)
        }
        health.received(isDown: false)
        #expect(health.sample(isDown: false, now: 5.1) == false)
    }

    @Test func missingShortGestureReconnectsAfterRelease() {
        var health = FnTapHealth()
        #expect(health.sample(isDown: true, now: 0) == false)
        #expect(health.sample(isDown: false, now: 0.1) == false)
        #expect(health.sample(isDown: false, now: 0.2) == true)
        #expect(health.sample(isDown: false, now: 1) == false)
    }

    @Test func lateDeliveryWithinGracePeriodCancelsRecovery() {
        var health = FnTapHealth()
        #expect(health.sample(isDown: true, now: 0) == false)
        health.received(isDown: true)
        health.received(isDown: false)
        #expect(health.sample(isDown: false, now: 0.2) == false)
    }

    @Test func heldMissingGestureReconnectsOnceUntilNextPress() {
        var health = FnTapHealth()
        #expect(health.sample(isDown: true, now: 0) == false)
        #expect(health.sample(isDown: true, now: 0.2) == true)
        #expect(health.sample(isDown: true, now: 1) == false)
        #expect(health.sample(isDown: false, now: 2) == false)
        #expect(health.sample(isDown: true, now: 3) == false)
        #expect(health.sample(isDown: true, now: 3.2) == true)
    }

    @Test func receivingOnlyReleaseDoesNotHideMissingPress() {
        var health = FnTapHealth()
        #expect(health.sample(isDown: true, now: 0) == false)
        health.received(isDown: false)
        #expect(health.sample(isDown: false, now: 0.2) == true)
    }

    @Test func completeDeliveryBetweenSamplesNeedsNoReconnect() {
        var health = FnTapHealth()
        health.received(isDown: true)
        health.received(isDown: false)
        #expect(health.sample(isDown: true, now: 0) == false)
        #expect(health.sample(isDown: false, now: 0.2) == false)
    }

    @Test func reconnectDuringMissedGestureNeverStartsRecordingOnRelease() {
        let shortcut = Shortcut(keyCode: 18, key: "1", command: false)
        var machine = FnStateMachine(shortcut: shortcut)
        #expect(machine.interrupt(fnIsDown: true).isEmpty)
        #expect(machine.handle(.fnUp).effects.isEmpty)
        _ = machine.handle(.fnDown(shift: false, hasOtherModifiers: false))
        #expect(machine.handle(.fnUp).effects == [.pressChanged(false), .pulse(shortcut)])
    }

    @Test func releaseLostWhileReconnectingDoesNotDiscardNextGesture() {
        let shortcuts = [
            Shortcut(keyCode: 18, key: "1", command: false),
            Shortcut(keyCode: 19, key: "2", command: false),
            Shortcut(keyCode: 65535, key: "", shift: true, command: false)
        ]
        for shortcut in shortcuts {
            var machine = FnStateMachine(shortcut: shortcut)
            _ = machine.interrupt(fnIsDown: true)
            // No Fn-up event is delivered to the new tap.
            machine.observePhysicalFn(isDown: false)
            #expect(machine.handle(.fnDown(shift: false, hasOtherModifiers: false)).effects == [.pressChanged(true)])
            #expect(machine.handle(.fnUp).effects == [.pressChanged(false), .pulse(shortcut)])
        }
    }

    @Test func physicalObservationNeverDispatchesCancelledGesture() {
        let shortcut = Shortcut(keyCode: 18, key: "1", command: false)
        var machine = FnStateMachine(shortcut: shortcut)
        _ = machine.handle(.fnDown(shift: false, hasOtherModifiers: false))
        _ = machine.interrupt(fnIsDown: true)
        machine.observePhysicalFn(isDown: true)
        #expect(machine.handle(.fnDown(shift: false, hasOtherModifiers: false)).effects.isEmpty)
        machine.observePhysicalFn(isDown: false)
        #expect(machine.handle(.fnUp).effects.isEmpty)
        _ = machine.handle(.fnDown(shift: false, hasOtherModifiers: false))
        #expect(machine.handle(.fnUp).effects == [.pressChanged(false), .pulse(shortcut)])
    }

    @Test func physicalObservationDoesNotAlterNormalGesture() {
        let shortcut = Shortcut(keyCode: 18, key: "1", command: false)
        var machine = FnStateMachine(shortcut: shortcut)
        _ = machine.handle(.fnDown(shift: false, hasOtherModifiers: false))
        machine.observePhysicalFn(isDown: false)
        #expect(machine.handle(.fnUp).effects == [.pressChanged(false), .pulse(shortcut)])
    }
}
