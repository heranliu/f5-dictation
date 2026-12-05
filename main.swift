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
    switch targetShortcut() {
    case .codex: print("Codex")
    case .web: print("ChatGPT web")
    case nil: print("pass through")
    }
    exit(0)
}

if arguments.contains("--login-status") {
    print(loginStatus())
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

guard AXIsProcessTrusted(), listener.start() else { exit(1) }
application.run()
