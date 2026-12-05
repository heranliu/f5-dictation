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
            // Codex and Chat share the same desktop composer and shortcut.
            return a == b && (x == .web) == (y == .web) && CFEqual(one, two)
        default: return false
        }
    }
}

typealias DesktopDictationButton = (button: AXUIElement, action: ComposerButtonAction)

// This cache lasts one F5 press. React can replace a microphone with a Stop
// or Send button between key presses, sometimes reusing the same AX object.
struct DesktopButtonPress {
    var match: DesktopDictationButton?
    private(set) var consumed = false

    mutating func perform(only requested: ComposerButtonAction? = nil,
                          recheck: (AXUIElement) -> ComposerButtonAction?,
                          rediscover: () -> DesktopDictationButton?,
                          press: (AXUIElement, ComposerButtonAction) -> Void) -> Bool {
        if consumed { return true }
        guard let original = match, requested == nil || requested == original.action else { return false }
        consumed = true
        if recheck(original.button) == original.action {
            press(original.button, original.action)
        } else if let fresh = rediscover(), fresh.action == original.action,
                  recheck(fresh.button) == original.action {
            press(fresh.button, fresh.action)
        }
        // A timed-out AXPress may already have reached the app. Never follow it
        // with a second press or a synthetic keyboard shortcut.
        return true
    }
}

enum DesktopFinishStep { case stop, wait, released, retire }

struct DesktopRecordingPhase {
    let began: TimeInterval
    var stopSent: TimeInterval?
    var stopAcknowledged = false

    func next(now: TimeInterval, hasStop: Bool, inputActive: Bool?, visibleIdle: Bool,
              inOriginalWindow: Bool) -> DesktopFinishStep {
        if let sent = stopSent, now - sent < 0.45 { return .wait }
        if hasStop { return .stop }
        // Accessibility and Core Audio can both still report idle while the
        // renderer is opening the device. A second tap in this interval is a stop.
        if now - began < 1.5 { return .wait }
        // Another feature in ChatGPT may continue using its microphone after
        // our confirmed Stop. The original composer's visible idle control wins.
        if visibleIdle && stopAcknowledged { return .released }
        if inputActive == true { return .wait }
        if visibleIdle || (inputActive == false && !inOriginalWindow) { return .released }
        // When the UI disappears and audio is idle (or unavailable on older
        // macOS), discard the stale owner without treating this tap as a start.
        if now - (stopSent ?? began) >= 4 { return .retire }
        return .wait
    }
}

private final class DesktopRecording {
    let pid: pid_t
    let window: AXUIElement
    var phase: DesktopRecordingPhase
    var scheduled: DispatchWorkItem?

    init(pid: pid_t, window: AXUIElement, now: TimeInterval) {
        self.pid = pid
        self.window = window
        phase = DesktopRecordingPhase(began: now)
    }

    func cancelWork() {
        scheduled?.cancel()
        scheduled = nil
    }
}

private struct HotkeyDestination {
    let mode: DictationMode
    var composer: DictationRoute?
    var button: DesktopDictationButton?

    var description: String {
        if let button { return button.action == .start ? "desktop conversation microphone" : "desktop conversation stop" }
        switch composer {
        case .composer(_, .codex, _): return "Codex shortcut"
        case .composer(_, .chat, _): return "ChatGPT desktop shortcut"
        case .composer(_, .web, _): return "ChatGPT web shortcut"
        default: return mode == .global ? "global shortcut" : "pass through"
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
    private static let traceEnabled = CommandLine.arguments.contains("--trace-route")

    private static func trace(_ message: @autoclosure () -> String) {
        if traceEnabled { fputs(message() + "\n", stderr) }
    }

    private var key = MicrophoneKey()
    private var router = DictationRouter()
    private var desktopRecording: DesktopRecording?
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
                    let mode = DictationMode.current
                    guard let app = NSWorkspace.shared.frontmostApplication else { return false }
                    if mode == .global {
                        // Every plain microphone F5 is consumed in global mode.
                        // Release the HID event before making synchronous AX
                        // requests to the foreground app that receives input.
                        DispatchQueue.main.async {
                            _ = listener.handlePress(mode: mode, app: app)
                        }
                        return true
                    }
                    return listener.handlePress(mode: mode, app: app)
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
        desktopRecording?.cancelWork()
        desktopRecording = nil
        router = DictationRouter()
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        source = nil
        tap = nil
        key = MicrophoneKey()
    }

    deinit { stop() }

    static func currentRouteDescription() -> String {
        guard let app = NSWorkspace.shared.frontmostApplication,
              let selection = currentDestination(mode: .current, app: app) else { return "focus changed" }
        return selection.description
    }

    private static func currentDestination(mode: DictationMode, app: NSRunningApplication) -> HotkeyDestination? {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else { return nil }
        let desktop = app.bundleIdentifier == "com.openai.codex"
        var result = HotkeyDestination(mode: mode)
        if desktop, mode == .global, let window = origin(in: app, target: .chat),
           let button = desktopDictationControl(in: window) {
            result.composer = .composer(app.processIdentifier, .chat, window)
            result.button = button
        } else if let target = targetShortcut(in: app, includeChatGPT: mode == .global) {
            guard let original = origin(in: app, target: target) else { return nil }
            result.composer = .composer(app.processIdentifier, target, original)
            // Global mode already searched for the control. A recognized
            // conversation can still use its built-in shortcut while the UI redraws.
            if desktop, mode == .scoped { result.button = desktopDictationControl(in: original) }
        }
        return NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier ? result : nil
    }

    private static func isForeground(_ session: DesktopRecording) -> Bool {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier == session.pid,
              let window = origin(in: app, target: .chat) else { return false }
        return CFEqual(window, session.window)
    }

    // Only one bounded retry job exists for this recording. A second F5
    // replaces any preview job with a request to finish the original session.
    private func schedule(_ session: DesktopRecording, delays: ArraySlice<TimeInterval>,
                          attempt: @escaping (DesktopRecording) -> Bool) {
        guard let delay = delays.first else { return }
        let work = DispatchWorkItem { [weak self, weak session] in
            guard let self, let session, self.desktopRecording === session,
                  session.scheduled?.isCancelled == false else { return }
            session.scheduled = nil
            if !attempt(session) { self.schedule(session, delays: delays.dropFirst(), attempt: attempt) }
        }
        session.scheduled = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func beganDesktopRecording(_ session: DesktopRecording, preview: Bool) {
        desktopRecording?.cancelWork()
        desktopRecording = session
        router = DictationRouter()
        Self.trace("desktop recording started")
        guard preview, wantsDesktopLivePreview() else { return }
        schedule(session, delays: [0.20, 0.35, 0.55, 0.8, 1.0]) { active in
            guard Self.isForeground(active), wantsDesktopLivePreview() else { return true }
            if showDesktopLivePreview(in: active.window) {
                Self.trace("desktop preview shown")
                return true
            }
            return false
        }
    }

    // desktopStopControl revalidates the original window and the enabled Stop
    // action immediately before returning. It also works in a background window.
    private func sendStop(_ stop: AXUIElement, for session: DesktopRecording) -> Bool {
        let result = AXUIElementPerformAction(stop, kAXPressAction as CFString)
        Self.trace("desktop stop AXPress result=\(result.rawValue)")
        if result == .success || result == .cannotComplete {
            session.phase.stopSent = ProcessInfo.processInfo.systemUptime
            session.phase.stopAcknowledged = result == .success
            return true
        }
        return false
    }

    private func finishOwnedDesktop() -> Bool {
        guard let session = desktopRecording else { return false }
        session.cancelWork()
        guard NSRunningApplication(processIdentifier: session.pid)?.bundleIdentifier == "com.openai.codex" else {
            desktopRecording = nil
            return false
        }
        let now = ProcessInfo.processInfo.systemUptime
        let stop = desktopStopControl(in: session.window)
        let input = stop == nil ? Self.recording(.composer(session.pid, .chat, session.window)) : nil
        let focused = Self.isForeground(session)
        let checkIdle = stop == nil && (input != true || session.phase.stopAcknowledged) &&
            focused && now - session.phase.began >= 1.5
        let idle = checkIdle && desktopDictationControl(in: session.window)?.action == .start
        switch session.phase.next(now: now, hasStop: stop != nil, inputActive: input,
                                  visibleIdle: idle, inOriginalWindow: focused) {
        case .released:
            desktopRecording = nil
            return false
        case .retire:
            desktopRecording = nil
            return true
        case .stop:
            if let stop, sendStop(stop, for: session) { return true }
        case .wait:
            if session.phase.stopSent != nil { return true }
        }
        // If the second key arrived before the recording controls mounted,
        // complete that key as soon as the explicit Stop appears. Never start.
        schedule(session, delays: [0.12, 0.22, 0.40, 0.65, 0.8]) { [weak self] active in
            guard let self else { return true }
            guard let stop = desktopStopControl(in: active.window) else { return false }
            return self.sendStop(stop, for: active)
        }
        return true
    }

    private func handlePress(mode: DictationMode, app: NSRunningApplication) -> Bool {
        if finishOwnedDesktop() { return true }
        guard let selection = Self.currentDestination(mode: mode, app: app) else { return mode == .global }
        var button = DesktopButtonPress(match: selection.button)
        var started: (session: DesktopRecording, preview: Bool)?
        func pressButton(in window: AXUIElement, only action: ComposerButtonAction? = nil) -> Bool {
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier,
                  let focused = Self.origin(in: app, target: .chat), CFEqual(focused, window) else { return true }
            return button.perform(only: action, recheck: desktopDictationAction, rediscover: {
                desktopDictationControl(in: window)
            }, press: { element, action in
                let result = AXUIElementPerformAction(element, kAXPressAction as CFString)
                Self.trace("desktop \(action == .start ? "microphone" : "stop") AXPress result=\(result.rawValue)")
                if action == .start && (result == .success || result == .cannotComplete) {
                    started = (DesktopRecording(pid: app.processIdentifier, window: window,
                                                now: ProcessInfo.processInfo.systemUptime), result == .success)
                }
            })
        }
        let current = selection.composer
        let consumed = router.press(mode: mode, composer: current, now: ProcessInfo.processInfo.systemUptime,
                            recording: Self.recording, finishComposer: { prior in
            guard case let .composer(pid, target, original) = prior else { return false }
            // Work and Codex share a desktop window. The current observation
            // can finish a previous recording without traversing its controls twice.
            if case let .composer(currentPID, currentTarget, window) = current,
               currentPID == pid, currentTarget != .web, target != .web, CFEqual(window, original) {
                return pressButton(in: original, only: .stop)
            }
            let stopped = finishComposerDictation(in: original, target: target)
            if stopped { Self.trace("previous composer stop AXPress result=0") }
            return stopped
        }, globalRecorderVisible: Self.globalRecorderVisible, send: { route in
            if case let .composer(_, target, original) = route, target != .web, pressButton(in: original) {
                return true
            }
            return Self.dispatch(route)
        }) {
            DispatchQueue.main.async { showGlobalSetup() }
        }
        if let started { beganDesktopRecording(started.session, preview: started.preview) }
        return consumed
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
        guard case let .composer(pid, target, original) = route else {
            let sent = GlobalRelay.send()
            trace(sent ? "global shortcut posted" : "global shortcut unavailable")
            return sent
        }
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
        trace(target == .web ? "web composer shortcut posted" : "desktop composer shortcut posted")
        return true
    }
}
