import AppKit
import CoreGraphics

enum DictationTarget {
    case codex
    case web
}

extension DictationMode {
    func handlePress(scoped: () -> Bool, global: () -> Bool, needsSetup: () -> Void) -> Bool {
        switch self {
        case .scoped: return scoped()
        case .global:
            if !global() { needsSetup() }
            // The user chose ChatGPT. Don't start another dictation service
            // when the desktop app or its shortcut becomes unavailable.
            return true
        }
    }
}

/// Tracks only the microphone key. Its release follows its original press,
/// even if focus or modifier keys have changed in the meantime.
struct MicrophoneKey {
    private var consumedPress = false
    private static let modifiedKey: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate, .maskShift]

    mutating func consume(type: CGEventType, code: Int64, flags: CGEventFlags,
                          repeats: Bool, perform: () -> Bool) -> Bool {
        guard code == 176 else { return false }
        switch type {
        case .keyDown:
            if repeats { return consumedPress }
            consumedPress = flags.intersection(Self.modifiedKey).isEmpty && perform()
            return consumedPress
        case .keyUp:
            defer { consumedPress = false }
            return consumedPress
        default:
            return false
        }
    }
}

final class HotkeyListener {
    private var key = MicrophoneKey()
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    /// Call on the main thread, and retain the listener until shutdown.
    func start() -> Bool {
        if tap != nil { return true }
        let mask = (CGEventMask(1) << CGEventType.keyDown.rawValue)
                 | (CGEventMask(1) << CGEventType.keyUp.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let listener = Unmanaged<HotkeyListener>.fromOpaque(context).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                listener.key = MicrophoneKey()
                if let tap = listener.tap { CGEvent.tapEnable(tap: tap, enable: true) }
                return Unmanaged.passUnretained(event)
            }
            let consumed = listener.key.consume(
                type: type, code: event.getIntegerValueField(.keyboardEventKeycode),
                flags: event.flags, repeats: event.getIntegerValueField(.keyboardEventAutorepeat) != 0,
                perform: {
                    DictationMode.current.handlePress(scoped: HotkeyListener.dispatchShortcut, global: GlobalRelay.send) {
                        // Leave the event tap before displaying a settings window.
                        DispatchQueue.main.async { showGlobalSetup() }
                    }
                }
            )
            return consumed ? nil : Unmanaged.passUnretained(event)
        }

        // Some macOS versions restrict the HID location to privileged callers.
        for location in [CGEventTapLocation.cghidEventTap, .cgSessionEventTap] {
            guard let port = CGEvent.tapCreate(tap: location, place: .headInsertEventTap,
                                               options: .defaultTap, eventsOfInterest: mask,
                                               callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque())
            else { continue }
            guard let runLoopSource = CFMachPortCreateRunLoopSource(nil, port, 0) else {
                CFMachPortInvalidate(port)
                continue
            }
            tap = port
            source = runLoopSource
            CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
            if CGEvent.tapIsEnabled(tap: port) { return true }
            stop()
        }
        return false
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        source = nil
        tap = nil
        key = MicrophoneKey()
    }

    deinit { stop() }

    private static func dispatchShortcut() -> Bool {
        guard let initial = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              let target = targetShortcut(),
              NSWorkspace.shared.frontmostApplication?.processIdentifier == initial,
              let source = CGEventSource(stateID: .privateState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: 2, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: 2, keyDown: false)
        else { return false }
        let flags: CGEventFlags = target == .codex ? [.maskCommand, .maskShift] : [.maskControl, .maskShift]
        down.flags = flags
        up.flags = flags
        // Deliver D to the verified frontmost process without changing the
        // physical state of Shift, Command or Control for any other app.
        down.postToPid(initial)
        up.postToPid(initial)
        return true
    }
}
