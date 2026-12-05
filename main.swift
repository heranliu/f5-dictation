import AppKit
import ApplicationServices
import ServiceManagement

let arguments = CommandLine.arguments.dropFirst()
let application = NSApplication.shared
application.setActivationPolicy(.prohibited)

func loginStatus() -> String {
    switch SMAppService.mainApp.status {
    case .enabled: return "enabled"
    case .notRegistered: return "not registered"
    case .requiresApproval: return "requires approval"
    case .notFound: return "not found"
    @unknown default: return "unknown"
    }
}

let listener = HotkeyListener()

if arguments.contains("--prepare") {
    // The existing mapping continues to work until this app has permission.
    let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
    if !AXIsProcessTrustedWithOptions(prompt) {
        while !AXIsProcessTrusted() {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 1))
        }
    }
    // No event loop runs with this probe installed. It cannot consume a keystroke.
    let ready = listener.start()
    print(ready ? "Accessibility and active event tap ready" : "Event tap unavailable")
    exit(ready ? 0 : 1)
}

if arguments.contains("--scope") {
    switch targetShortcut(includeChatGPT: DictationMode.current == .global) {
    case .codex: print("Codex")
    case .chat: print("ChatGPT desktop")
    case .web: print("ChatGPT web")
    case nil: print(DictationMode.current == .global ? "global dictation" : "pass through")
    }
    exit(0)
}

if arguments.contains("--login-status") {
    print(loginStatus())
    exit(0)
}

if arguments.contains("--status") {
    let shortcut = GlobalRelay.availability()
    print("mode=\(DictationMode.current.rawValue) accessibility=\(AXIsProcessTrusted()) globalShortcutReady=\(shortcut == .ready) globalShortcutState=\(shortcut.rawValue) showsMenuBarIcon=\(UserDefaults.standard.showsMenuBarIcon)")
    exit(0)
}

if arguments.contains("--enable-login") {
    do {
        if SMAppService.mainApp.status != .enabled { try SMAppService.mainApp.register() }
        print(loginStatus())
        exit(SMAppService.mainApp.status == .enabled ? 0 : 2)
    } catch {
        fputs("Could not register the login item: \(error)\n", stderr)
        exit(1)
    }
}

if arguments.contains("--disable-login") {
    do {
        if SMAppService.mainApp.status != .notRegistered { try SMAppService.mainApp.unregister() }
        print(loginStatus())
        exit(0)
    } catch {
        fputs("Could not remove the login item: \(error)\n", stderr)
        exit(1)
    }
}

application.setActivationPolicy(.accessory)
// During an upgrade, the old listener can keep handling F5 while macOS
// waits for the user to authorize the locally signed replacement.
let previousInstances = arguments.contains("--upgrade")
    ? NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
        .filter { $0.processIdentifier != getpid() && $0.bundleURL?.standardizedFileURL == Bundle.main.bundleURL.standardizedFileURL }
    : []
let menu = ModeSettingsMenu(globalShortcutReady: GlobalRelay.ready, openGlobalSettings: showGlobalSetup)
application.delegate = menu

func enableListener() -> Bool {
    let ready = AXIsProcessTrusted() && listener.start()
    menu.setListenerReady(ready)
    if ready {
        for previous in previousInstances where !previous.isTerminated {
            kill(previous.processIdentifier, SIGTERM)
        }
    }
    return ready
}

// A locally signed update can require a fresh Accessibility grant. Keep the
// menu usable and stop checking as soon as the event tap is installed.
if !enableListener() {
    Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { timer in
        if enableListener() { timer.invalidate() }
    }
}
application.run()
