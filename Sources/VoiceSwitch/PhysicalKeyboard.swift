import Foundation
import IOKit.hid
import VoiceSwitchCore

/// Physical keyboard reports arrive independently of the Quartz event-tap chain.
/// Devices are opened for shared observation; keyboard ownership stays with macOS.
@MainActor final class PhysicalKeyboard {
    var onInput: ((FnStateMachine.Input) -> Void)?
    var onAvailabilityChanged: ((Bool) -> Void)?
    var onDeviceRemoved: (() -> Void)?
    private(set) var state = PhysicalKeyboardState()
    private(set) var isAvailable = false
    private var manager: IOHIDManager?
    private var fnDevices: Set<UInt64> = []

    func start() {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
        self.manager = manager
        IOHIDManagerSetDeviceMatching(manager, [kIOHIDDeviceUsagePageKey: 1, kIOHIDDeviceUsageKey: 6] as CFDictionary)
        IOHIDManagerSetInputValueMatchingMultiple(manager, [
            [kIOHIDElementUsagePageKey: 7],
            [kIOHIDElementUsagePageKey: 12],
            [kIOHIDElementUsagePageKey: 0xff, kIOHIDElementUsageKey: 3],
            [kIOHIDElementUsagePageKey: 0xff01, kIOHIDElementUsageKey: 3]
        ] as CFArray)
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, result, _, device in
            guard let context, result == kIOReturnSuccess else { return }
            MainActor.assumeIsolated {
                Unmanaged<PhysicalKeyboard>.fromOpaque(context).takeUnretainedValue().add(device)
            }
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, device in
            guard let context else { return }
            MainActor.assumeIsolated {
                let owner = Unmanaged<PhysicalKeyboard>.fromOpaque(context).takeUnretainedValue()
                let id = PhysicalKeyboard.id(device)
                owner.state.remove(device: id)
                owner.fnDevices.remove(id)
                owner.onDeviceRemoved?()
                owner.updateAvailability()
            }
        }, context)
        IOHIDManagerRegisterInputValueCallback(manager, { context, result, _, value in
            guard let context, result == kIOReturnSuccess else { return }
            MainActor.assumeIsolated {
                let owner = Unmanaged<PhysicalKeyboard>.fromOpaque(context).takeUnretainedValue()
                let element = IOHIDValueGetElement(value)
                let device = IOHIDElementGetDevice(element)
                let input = owner.state.receive(
                    device: PhysicalKeyboard.id(device),
                    key: .init(page: IOHIDElementGetUsagePage(element), usage: IOHIDElementGetUsage(element)),
                    down: IOHIDValueGetIntegerValue(value) != 0
                )
                if owner.isAvailable, let input { owner.onInput?(input) }
            }
        }, context)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        if IOHIDManagerOpen(manager, 0) == kIOReturnSuccess,
           let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> {
            for device in devices { add(device) }
        }
    }

    func stop() {
        if let manager {
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            IOHIDManagerClose(manager, 0)
        }
        manager = nil
        fnDevices.removeAll()
        state = PhysicalKeyboardState()
        isAvailable = false
    }

    private func add(_ device: IOHIDDevice) {
        guard let elements = IOHIDDeviceCopyMatchingElements(device, nil, 0) as? [IOHIDElement] else { return }
        let keys = elements.filter { (1...3).contains(IOHIDElementGetType($0).rawValue) }
        let id = Self.id(device)
        for element in keys {
            let key = PhysicalKeyboardState.Key(page: IOHIDElementGetUsagePage(element), usage: IOHIDElementGetUsage(element))
            if key.isFn { fnDevices.insert(id) }
            withUnsafeTemporaryAllocation(of: Unmanaged<IOHIDValue>.self, capacity: 1) { value in
                if IOHIDDeviceGetValue(device, element, value.baseAddress!) == kIOReturnSuccess {
                    // Seed held keys without dispatching a gesture on attachment.
                    _ = state.receive(device: id, key: key, down: IOHIDValueGetIntegerValue(value[0].takeUnretainedValue()) != 0)
                }
            }
        }
        updateAvailability()
    }

    private func updateAvailability() {
        let available = !fnDevices.isEmpty
        if available != isAvailable {
            isAvailable = available
            onAvailabilityChanged?(available)
        }
    }

    private static func id(_ device: IOHIDDevice) -> UInt64 {
        var id: UInt64 = 0
        IORegistryEntryGetRegistryEntryID(IOHIDDeviceGetService(device), &id)
        return id
    }
}

/// Translates physical HID edges into gestures. Only held-key state is retained.
struct PhysicalKeyboardState {
    struct Key: Hashable {
        let page: UInt32
        let usage: UInt32
        // Apple TopCase Fn and Apple vendor-keyboard Fn.
        var isFn: Bool { (page == 0xff || page == 0xff01) && usage == 3 }
        var isShift: Bool { page == 7 && (usage == 225 || usage == 229) }
        var isKeyboardInput: Bool { isFn || (page == 7 && (4...231).contains(usage)) || (page == 12 && usage > 0) }
    }

    private var devices: [UInt64: Set<Key>] = [:]
    private var held: Set<Key> { devices.values.reduce(into: []) { $0.formUnion($1) } }
    var fnIsDown: Bool { held.contains { $0.isFn } }
    var modifierUsages: Set<UInt32> { Set(held.filter { $0.page == 7 && (224...231).contains($0.usage) }.map(\.usage)) }

    mutating func remove(device: UInt64) { devices.removeValue(forKey: device) }

    mutating func receive(device: UInt64, key: Key, down: Bool) -> FnStateMachine.Input? {
        guard key.isKeyboardInput else { return nil }
        let before = held
        if down { devices[device, default: []].insert(key) }
        else { devices[device]?.remove(key) }
        let after = held
        guard before != after else { return nil }
        if key.isFn {
            let wasDown = before.contains { $0.isFn }
            let isDown = after.contains { $0.isFn }
            guard wasDown != isDown else { return nil }
            return isDown ? .fnDown(shift: after.contains { $0.isShift }, hasOtherModifiers: after.contains { !$0.isFn && !$0.isShift }) : .fnUp
        }
        if key.isShift {
            let wasDown = before.contains { $0.isShift }
            let isDown = after.contains { $0.isShift }
            return wasDown == isDown ? nil : .shiftChanged(isDown: isDown)
        }
        return down ? .chord : nil
    }
}
