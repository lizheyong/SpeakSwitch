import CoreGraphics
import Testing
import VoiceSwitchCore
@testable import VoiceSwitch

@Suite @MainActor struct FnRecoveryTests {
    private let shortcut = Shortcut(keyCode: 19, key: "2", command: false)
    private let tag: Int64 = 0x4F4E45464E

    @Test func missingOrdinaryKeyUpDoesNotBlockFollowingDictation() {
        var keys = PressedKeyState()
        var machine = FnStateMachine(shortcut: shortcut)
        keys.observe(0, isDown: true)
        // A different tap consumed the release before it reached us.
        #expect(keys.hasPressedKeys)
        keys.reconcile { _ in false }
        _ = machine.handle(.fnDown(shift: false, hasOtherModifiers: keys.hasPressedKeys))
        #expect(machine.handle(.fnUp).effects == [.pressChanged(false), .pulse(shortcut)])
    }

    @Test func keyStillPhysicallyHeldPreservesFnCombination() {
        var keys = PressedKeyState()
        var machine = FnStateMachine(shortcut: shortcut)
        keys.observe(123, isDown: true)
        keys.observe(0, isDown: true)
        keys.reconcile { $0 == 123 }
        #expect(machine.handle(.fnDown(shift: false, hasOtherModifiers: keys.hasPressedKeys)).consume == false)
        #expect(machine.handle(.fnUp).effects.isEmpty)
        keys.observe(123, isDown: false)
        #expect(!keys.hasPressedKeys)
    }

    @Test func interruptionWithMissingReleasesAllowsRepeatedFreshGestures() {
        var keys = PressedKeyState()
        var machine = FnStateMachine(shortcut: shortcut)
        for _ in 0..<100 {
            keys.observe(0, isDown: true)
            _ = machine.handle(.fnDown(shift: false, hasOtherModifiers: true))
            // The tap was unavailable for both A-up and Fn-up.
            _ = machine.interrupt(fnIsDown: false)
            keys.reconcile { _ in false }
            _ = machine.handle(.fnDown(shift: false, hasOtherModifiers: keys.hasPressedKeys))
            #expect(machine.handle(.fnUp).effects == [.pressChanged(false), .pulse(shortcut)])
        }
    }

    @Test func nextFnClearsMissedModifierReleaseBeforeForwarding() {
        var modifiers = PhysicalModifierState(flags: CGEventFlags(rawValue: 0x80020))
        modifiers.observe(fn(flags: .maskSecondaryFn), ignoring: tag)
        #expect(modifiers.keys.isEmpty)
        let events = FnRouter.makeShortcutEvents(shortcut: shortcut, down: false, physicalModifiers: modifiers.keys)
        #expect(events.last?.flags == [])
        #expect(events.count == 3) // key-up, Option-up, Control-up; no restored Option.
    }

    @Test func fnDuringPostedChordDoesNotAdoptSyntheticModifiers() {
        var modifiers = PhysicalModifierState(flags: CGEventFlags(rawValue: 0x20004))
        modifiers.observe(fn(flags: CGEventFlags(rawValue: 0x800000 | 0xe0025)), ignoring: tag)
        #expect(modifiers.keys.map(\.0) == [60])
    }

    @Test func restoredTaggedFnCannotClearPhysicalModifiers() {
        var modifiers = PhysicalModifierState(flags: CGEventFlags(rawValue: 0x20004))
        let restored = fn(flags: .maskSecondaryFn)
        restored.setIntegerValueField(.eventSourceUserData, value: tag)
        modifiers.observe(restored, ignoring: tag)
        #expect(modifiers.keys.map(\.0) == [60])
    }

    private func fn(flags: CGEventFlags) -> CGEvent {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: 63, keyDown: true)!
        event.type = .flagsChanged
        event.flags = flags
        return event
    }
}
