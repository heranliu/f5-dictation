import AppKit
import CoreAudio
import CoreGraphics
import Darwin

enum DictationTarget {
    case codex
    case chat
    case web
}

enum DictationRoute: Equatable {
    case global
    case composer(pid_t, DictationTarget, AXUIElement)

    static func == (lhs: Self, rhs: Self) -> Bool {
        switch (lhs, rhs) {
        case (.global, .global): return true
        case let (.composer(a, x, one), .composer(b, y, two)):
            return a == b && x == y && CFEqual(one, two)
        default: return false
        }
    }
}

struct DictationRouter {
    private var last: (route: DictationRoute, time: TimeInterval)?

    mutating func press(mode: DictationMode, composer: DictationRoute?, now: TimeInterval,
                        recording: (DictationRoute) -> Bool?, finishComposer: (DictationRoute) -> Bool,
                        globalRecorderVisible: () -> Bool, send: (DictationRoute) -> Bool,
                        needsSetup: () -> Void) -> Bool {
        let next = composer ?? (mode == .global ? .global : nil)
        if let previous = last {
            if case .composer = previous.route, finishComposer(previous.route) {
                last = nil
                return true
            }
            if previous.route != next {
                let activity = recording(previous.route)
                if previous.route == .global && activity != false && globalRecorderVisible() {
                    if send(.global) { last = nil } else { needsSetup() }
                    return true
                }
                if activity == true {
                    // A background tab, a pet, or a different call can own the mic.
                    // Without a positive stop target, consume this one handoff.
                    last = nil
                    return true
                }
                // Audio capture can take a moment to start after dispatch.
                if now - previous.time < 0.8 { return true }
            }
        }
        last = nil
        guard let next else { return false }
        if send(next) {
            if mode == .global { last = (next, now) }
            return true
        }
        if next == .global {
            needsSetup()
            return true
        }
        // The target may have disappeared between identification and dispatch.
        // In global mode, keep this press away from any other recorder.
        return mode == .global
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
    private var router = DictationRouter()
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
                    listener.handlePress()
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

    private func handlePress() -> Bool {
        let mode = DictationMode.current
        guard let app = NSWorkspace.shared.frontmostApplication else { return false }
        let target = targetShortcut(in: app, includeChatGPT: mode == .global)
        let route: DictationRoute?
        if let target {
            guard let origin = Self.origin(in: app, target: target) else { return mode == .global }
            route = .composer(app.processIdentifier, target, origin)
        } else { route = nil }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else {
            return mode == .global
        }
        return router.press(mode: mode, composer: route, now: ProcessInfo.processInfo.systemUptime,
                            recording: Self.recording, finishComposer: { prior in
            guard case let .composer(_, target, origin) = prior else { return false }
            return finishComposerDictation(in: origin, target: target)
        }, globalRecorderVisible: Self.globalRecorderVisible, send: Self.dispatch) {
            DispatchQueue.main.async { showGlobalSetup() }
        }
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        AXUIElementSetMessagingTimeout(element, 0.015)
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &result) == .success else { return nil }
        return result
    }

    private static func elementAttribute(_ element: AXUIElement, _ name: String) -> AXUIElement? {
        guard let result = attribute(element, name), CFGetTypeID(result) == AXUIElementGetTypeID() else { return nil }
        return (result as! AXUIElement)
    }

    private static func origin(in app: NSRunningApplication, target: DictationTarget) -> AXUIElement? {
        let root = AXUIElementCreateApplication(app.processIdentifier)
        guard let window = elementAttribute(root, "AXFocusedWindow") else { return nil }
        guard target == .web else { return window }
        func validURL(_ value: CFTypeRef?) -> Bool {
            let url = (value as? URL) ?? (value as? String).flatMap(URL.init(string:))
            return url.map(isChatGPTWebURL) == true
        }
        let document = attribute(window, "AXDocument")
        if let document, !validURL(document) { return nil }
        // Revalidate the page the shortcut will be sent to, even if a new tab
        // took focus after the initial scope check.
        let deadline = ProcessInfo.processInfo.systemUptime + 0.065
        var page: AXUIElement?
        var node = elementAttribute(root, "AXFocusedUIElement")
        while let current = node, ProcessInfo.processInfo.systemUptime < deadline {
            if CFEqual(current, window) { return page }
            if attribute(current, "AXRole") as? String == "AXWebArea" {
                guard validURL(attribute(current, "AXURL")) else { return nil }
                page = current
                if document != nil { return current }
            }
            node = elementAttribute(current, "AXParent")
        }
        return nil
    }

    private static func globalRecorderVisible() -> Bool {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.openai.codex").first,
              let windows = attribute(AXUIElementCreateApplication(app.processIdentifier), "AXWindows") as? [AXUIElement],
              let visible = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                       kCGNullWindowID) as? [[String: Any]] else { return false }
        // The global recorder is a non-activating 720 × 180 floating panel. A
        // normal conversation titled “Dictation” does not satisfy these checks.
        let visiblePanel = visible.contains { info in
            guard info[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier,
                  info[kCGWindowLayer as String] as? Int == NSWindow.Level.floating.rawValue,
                  let bounds = info[kCGWindowBounds as String] as? [String: CGFloat] else { return false }
            return bounds["Width"] == 720 && bounds["Height"] == 180
        }
        return visiblePanel && windows.contains { window in
            guard attribute(window, "AXTitle") as? String == "Dictation",
                  let value = attribute(window, "AXSize"), CFGetTypeID(value) == AXValueGetTypeID() else { return false }
            var size = CGSize.zero
            return AXValueGetValue(value as! AXValue, .cgSize, &size) && size == CGSize(width: 720, height: 180)
        }
    }

    // Query process activity only on a change of destination. This public Core
    // Audio property is optional on older macOS and does not expose audio.
    private static func recording(_ route: DictationRoute) -> Bool? {
        let app: NSRunningApplication?
        switch route {
        case .global: app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.openai.codex").first
        case let .composer(pid, _, _): app = NSRunningApplication(processIdentifier: pid)
        }
        guard let app, let bundle = app.bundleURL else { return false }
        var property = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &property, 0, nil, &size) == noErr else { return nil }
        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        guard count > 0 else { return false }
        var ids = [AudioObjectID](repeating: 0, count: count)
        let status = ids.withUnsafeMutableBytes {
            AudioObjectGetPropertyData(system, &property, 0, nil, &size, $0.baseAddress!)
        }
        guard status == noErr else { return nil }
        func scalar(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
            var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                     mElement: kAudioObjectPropertyElementMain)
            var value: UInt32 = 0, bytes: UInt32 = 4
            return AudioObjectGetPropertyData(id, &address, 0, nil, &bytes, &value) == noErr ? value : nil
        }
        let prefix = bundle.path + "/"
        for id in ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size) {
            guard scalar(id, kAudioProcessPropertyIsRunningInput) == 1,
                  let pid = scalar(id, kAudioProcessPropertyPID) else { continue }
            if pid_t(bitPattern: pid) == app.processIdentifier { return true }
            var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
            if proc_pidpath(pid_t(bitPattern: pid), &path, UInt32(path.count)) > 0 &&
                String(cString: path).hasPrefix(prefix) { return true }
        }
        return false
    }

    private static func dispatch(_ route: DictationRoute) -> Bool {
        guard case let .composer(pid, target, original) = route else { return GlobalRelay.send() }
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier == pid,
              let current = origin(in: app, target: target), CFEqual(current, original),
              NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              let code = GlobalRelay.relayKeyCode(),
              let source = CGEventSource(stateID: .privateState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false) else { return false }
        let flags: CGEventFlags = target == .web ? [.maskControl, .maskShift] : [.maskCommand, .maskShift]
        down.flags = flags
        up.flags = flags
        down.postToPid(pid)
        up.postToPid(pid)
        return true
    }
}
