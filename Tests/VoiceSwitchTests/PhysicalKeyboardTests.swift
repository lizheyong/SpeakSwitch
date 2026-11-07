import Testing
import VoiceSwitchCore
@testable import VoiceSwitch

struct PhysicalKeyboardTests {
    private let fn = PhysicalKeyboardState.Key(page: 0xff, usage: 3)
    private let shift = PhysicalKeyboardState.Key(page: 7, usage: 225)
    private let letter = PhysicalKeyboardState.Key(page: 7, usage: 4)
    private let shortcut = Shortcut(keyCode: 18, key: "1", command: false)

    @Test func completePhysicalGestureDispatchesWithoutQuartzEvents() {
        var keyboard = PhysicalKeyboardState()
        var machine = FnStateMachine(shortcut: shortcut)
        for _ in 0..<30 {
            let down = keyboard.receive(device: 1, key: fn, down: true)!
            #expect(machine.handle(down).effects == [.pressChanged(true)])
            #expect(keyboard.receive(device: 1, key: fn, down: true) == nil)
            let up = keyboard.receive(device: 1, key: fn, down: false)!
            #expect(machine.handle(up).effects == [.pressChanged(false), .pulse(shortcut)])
            #expect(keyboard.receive(device: 1, key: fn, down: false) == nil)
        }
    }

    @Test func shiftOnAnotherKeyboardSelectsTranslation() {
        var keyboard = PhysicalKeyboardState()
        let translation = Shortcut(keyCode: 18, key: "1", option: false)
        var machine = FnStateMachine(shortcut: shortcut, translation: translation)
        _ = keyboard.receive(device: 2, key: shift, down: true)
        _ = machine.handle(keyboard.receive(device: 1, key: fn, down: true)!)
        #expect(machine.handle(keyboard.receive(device: 1, key: fn, down: false)!).effects == [.pressChanged(false), .pulse(translation)])
        #expect(keyboard.modifierUsages == [225])
    }

    @Test func realFnCombinationDoesNotDictate() {
        var keyboard = PhysicalKeyboardState()
        var machine = FnStateMachine(shortcut: shortcut)
        _ = machine.handle(keyboard.receive(device: 1, key: fn, down: true)!)
        _ = machine.handle(keyboard.receive(device: 1, key: letter, down: true)!)
        #expect(machine.handle(keyboard.receive(device: 1, key: fn, down: false)!).effects.isEmpty)
        _ = keyboard.receive(device: 1, key: letter, down: false)
        _ = machine.handle(keyboard.receive(device: 1, key: fn, down: true)!)
        #expect(machine.handle(keyboard.receive(device: 1, key: fn, down: false)!).effects == [.pressChanged(false), .pulse(shortcut)])
    }

    @Test func keyHeldBeforeFnPreservesCombination() {
        var keyboard = PhysicalKeyboardState()
        _ = keyboard.receive(device: 2, key: letter, down: true)
        #expect(keyboard.receive(device: 1, key: fn, down: true) == .fnDown(shift: false, hasOtherModifiers: true))
        #expect(keyboard.receive(device: 2, key: letter, down: false) == nil)
    }

    @Test func removingKeyboardClearsItsModifiersWithoutInventingReleaseGesture() {
        var keyboard = PhysicalKeyboardState()
        _ = keyboard.receive(device: 2, key: shift, down: true)
        _ = keyboard.receive(device: 2, key: fn, down: true)
        keyboard.remove(device: 2)
        #expect(!keyboard.fnIsDown)
        #expect(keyboard.modifierUsages.isEmpty)
        #expect(keyboard.receive(device: 1, key: fn, down: true) == .fnDown(shift: false, hasOtherModifiers: false))
    }

    @Test func duplicateFnElementsRepresentOneGesture() {
        var keyboard = PhysicalKeyboardState()
        let vendorFn = PhysicalKeyboardState.Key(page: 0xff01, usage: 3)
        #expect(keyboard.receive(device: 1, key: fn, down: true) == .fnDown(shift: false, hasOtherModifiers: false))
        #expect(keyboard.receive(device: 1, key: vendorFn, down: true) == nil)
        #expect(keyboard.receive(device: 1, key: fn, down: false) == nil)
        #expect(keyboard.receive(device: 1, key: vendorFn, down: false) == .fnUp)
    }

    @Test func unrelatedVendorReportsDoNotCancelFn() {
        var keyboard = PhysicalKeyboardState()
        _ = keyboard.receive(device: 1, key: fn, down: true)
        #expect(keyboard.receive(device: 1, key: .init(page: 0xff00, usage: 6), down: true) == nil)
        #expect(keyboard.receive(device: 1, key: .init(page: 7, usage: 0), down: true) == nil)
        #expect(keyboard.receive(device: 1, key: fn, down: false) == .fnUp)
    }
}
