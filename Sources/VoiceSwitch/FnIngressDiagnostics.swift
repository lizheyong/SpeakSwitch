import ApplicationServices
import Foundation

/// Opt-in metadata for Fn delivery, including gestures that produce no shortcut.
/// Ordinary key codes and typed text never enter this log.
@MainActor final class FnIngressDiagnostics {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var lines: [String] = []
    private let writer = DispatchQueue(label: "app.voiceswitch.fn-diagnostics")
    private let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Voice Switch/fn-input.log")

    func note(_ message: String) {
        guard UserDefaults.standard.bool(forKey: "TraceFnShortcuts") else { return }
        lines.append("\(Date().timeIntervalSince1970) \(message)")
        lines = Array(lines.suffix(80))
        let contents = lines.joined(separator: "\n") + "\n"
        let destination = url
        writer.async {
            do {
                try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                try contents.write(to: destination, atomically: true, encoding: .utf8)
            } catch { NSLog("SpeakSwitch Fn diagnostic write failed: %@", error.localizedDescription) }
        }
    }

    func record(_ event: CGEvent, phase: String) {
        guard event.type == .flagsChanged,
              event.getIntegerValueField(.eventSourceUserData) != 0x4F4E45464E else { return }
        let key = event.getIntegerValueField(.keyboardEventKeycode)
        guard key == 63 || event.flags.contains(.maskSecondaryFn) else { return }
        note("\(phase) flags=0x\(String(event.flags.rawValue, radix: 16)) fnKey=\(key == 63)")
    }

    func start() {
        guard UserDefaults.standard.bool(forKey: "TraceFnShortcuts") else { return }
        note("start accessibility=\(AXIsProcessTrusted()) listen=\(CGPreflightListenEventAccess())")
        let callback: CGEventTapCallBack = { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            MainActor.assumeIsolated {
                let owner = Unmanaged<FnIngressDiagnostics>.fromOpaque(context).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    owner.note("HID observer interrupted")
                    if let tap = owner.tap { CGEvent.tapEnable(tap: tap, enable: true) }
                } else { owner.record(event, phase: "HID") }
            }
            return Unmanaged.passUnretained(event)
        }
        tap = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .listenOnly,
            eventsOfInterest: CGEventMask(1 << CGEventType.flagsChanged.rawValue),
            callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let tap else { note("HID observer unavailable"); return }
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        note("HID observer ready")
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil; source = nil
        note("routing stopped")
    }
}
