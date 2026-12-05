import AppKit
import Carbon
import Darwin

enum GlobalRelay {
    enum Availability: String {
        case appClosed, shortcutMissing, listenerInactive, ready
    }

    private struct Binding: Decodable {
        let command: String
        let key: String?
    }

    private static let flags: CGEventFlags = [.maskControl, .maskAlternate, .maskShift]
    private static var pendingRelease: CGEvent?

    // ChatGPT stores the selected command in its keyboard settings. Its live
    // release monitor distinguishes an active shortcut from a saved preference.
    static func availability() -> Availability {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.openai.codex")
        guard !apps.isEmpty else { return .appClosed }
        guard hasConfiguredShortcut() else { return .shortcutMissing }
        let registered = apps.contains { app in
            guard !app.isTerminated, let url = app.bundleURL else { return false }
            let monitor = url.appendingPathComponent("Contents/Resources/native/bare-modifier-monitor")
            return hasMonitor(parent: app.processIdentifier, executable: monitor.path)
        }
        return registered ? .ready : .listenerInactive
    }

    static func ready() -> Bool {
        availability() == .ready
    }

    static func send() -> Bool {
        guard ready(), let code = relayKeyCode(), let source = CGEventSource(stateID: .privateState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false)
        else { return false }
        down.flags = flags
        up.flags = flags
        // A second fast tap must never leave the previous synthetic key held.
        pendingRelease?.post(tap: .cghidEventTap)
        pendingRelease = up
        down.post(tap: .cghidEventTap)
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(45)) {
            guard pendingRelease === up else { return }
            up.post(tap: .cghidEventTap)
            pendingRelease = nil
        }
        return true
    }

    private static func hasConfiguredShortcut() -> Bool {
        guard let data = settingsFile("keybindings.json") else { return false }
        return matchesKeybindings(data)
    }

    fileprivate static func settingsFile(_ filename: String) -> Data? {
        let env = ProcessInfo.processInfo.environment
        let home = env["CODEX_HOME"].map { URL(fileURLWithPath: $0, isDirectory: true) } ??
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
        let fd = open(home.appendingPathComponent(filename).path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat()
        let limit = 1_048_576
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_size > 0, info.st_size <= limit,
              let data = try? handle.read(upToCount: limit + 1), data.count <= limit else { return nil }
        return data
    }

    static func matchesKeybindings(_ data: Data) -> Bool {
        guard let bindings = try? JSONDecoder().decode([Binding].self, from: data) else { return false }
        func matches(_ command: String) -> Bool {
            guard let key = bindings.first(where: { $0.command == command })?.key else { return false }
            let aliases = ["control": "ctrl", "option": "alt"]
            let parts = key.lowercased().components(separatedBy: "+").map {
                let part = $0.trimmingCharacters(in: .whitespaces)
                return aliases[part] ?? part
            }
            return parts.count == 4 && Set(parts) == ["ctrl", "alt", "shift", "d"]
        }
        return matches("globalDictationSingleTap") && !matches("globalDictationHold")
    }

    private static func hasMonitor(parent: pid_t, executable: String) -> Bool {
        // libproc returns a PID count; its buffer size argument is in bytes.
        let capacity = Int(proc_listchildpids(parent, nil, 0))
        guard capacity > 0 else { return false }
        var children = [pid_t](repeating: 0, count: capacity)
        let count = children.withUnsafeMutableBytes {
            proc_listchildpids(parent, $0.baseAddress, Int32($0.count))
        }
        guard count > 0 else { return false }
        var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        for pid in children.prefix(Int(count)) {
            guard proc_pidpath(pid, &path, UInt32(path.count)) > 0, String(cString: path) == executable
            else { continue }
            if matchesMonitor(argumentsOf: pid, executable: executable) { return true }
        }
        return false
    }

    private static func matchesMonitor(argumentsOf pid: pid_t, executable: String) -> Bool {
        // macOS needs a full-size buffer to return intact argv. Decode only
        // the six arguments of ChatGPT's verified helper and skip its environment.
        var query = [CTL_KERN, KERN_PROCARGS2, pid]
        var length = 0
        guard sysctl(&query, 3, nil, &length, nil, 0) == 0,
              length > MemoryLayout<Int32>.size, length <= 1_048_576 else { return false }
        var bytes = [UInt8](repeating: 0, count: length)
        guard sysctl(&query, 3, &bytes, &length, nil, 0) == 0, length > MemoryLayout<Int32>.size
        else { return false }
        let argc = bytes.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
        guard argc == 6, let pathEnd = bytes[4..<length].firstIndex(of: 0),
              let start = bytes[pathEnd..<length].firstIndex(where: { $0 != 0 }) else { return false }
        var args = [String]()
        var offset = start
        while args.count < argc {
            guard offset < length, let end = bytes[offset..<length].firstIndex(of: 0) else { return false }
            args.append(String(decoding: bytes[offset..<end], as: UTF8.self))
            offset = end + 1
        }
        guard args[0] == executable, args[1] == "--release-modifiers", args[3] == "--release-key",
              args[4].lowercased() == "d", args[5] == "--persistent" else { return false }
        return Set(args[2].split(separator: ",")) == ["control", "alternate", "shift"]
    }

    // ChatGPT maps a logical D to its physical position on the current layout.
    // When the layout lacks a Latin D it uses the ANSI D position.
    static func relayKeyCode() -> CGKeyCode? {
        if let layout = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
           let code = dPosition(in: layout) { return code }
        // Input methods such as Pinyin can expose no layout data themselves.
        if let ascii = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
           let code = dPosition(in: ascii) { return code }
        return CGKeyCode(kVK_ANSI_D)
    }

    private static func dPosition(in input: TISInputSource) -> CGKeyCode? {
        guard let property = TISGetInputSourceProperty(input, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue()
        guard let bytes = CFDataGetBytePtr(data) else { return nil }
        let layout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
        // The global handler recognizes the A–Z and 0–9 positions in a layout.
        let positions = [kVK_ANSI_D, kVK_ANSI_A, kVK_ANSI_B, kVK_ANSI_C, kVK_ANSI_E, kVK_ANSI_F,
                         kVK_ANSI_G, kVK_ANSI_H, kVK_ANSI_I, kVK_ANSI_J, kVK_ANSI_K, kVK_ANSI_L,
                         kVK_ANSI_M, kVK_ANSI_N, kVK_ANSI_O, kVK_ANSI_P, kVK_ANSI_Q, kVK_ANSI_R,
                         kVK_ANSI_S, kVK_ANSI_T, kVK_ANSI_U, kVK_ANSI_V, kVK_ANSI_W, kVK_ANSI_X,
                         kVK_ANSI_Y, kVK_ANSI_Z, kVK_ANSI_0, kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3,
                         kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
        let keyboardType = UInt32(LMGetKbdType())
        var chars = [UniChar](repeating: 0, count: 4)
        for code in positions {
            var dead: UInt32 = 0
            var count = 0
            let status = UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDisplay),
                                        0, keyboardType, OptionBits(kUCKeyTranslateNoDeadKeysMask),
                                        &dead, chars.count, &count, &chars)
            if status == noErr && count == 1 && (chars[0] == 0x64 || chars[0] == 0x44) {
                return CGKeyCode(code)
            }
        }
        return CGKeyCode(kVK_ANSI_D)
    }
}

// Read the boolean written by the desktop app's own Settings panel.
// When the file uses unsupported syntax, leave preview selection to ChatGPT.
func wantsDesktopLivePreview() -> Bool {
    guard let data = GlobalRelay.settingsFile("config.toml"),
          let configuration = String(data: data, encoding: .utf8) else { return false }
    return desktopPreviewEnabled(in: configuration)
}

func desktopPreviewEnabled(in configuration: String) -> Bool {
    // A table-looking line inside a TOML multiline string is not a setting.
    guard !configuration.contains(String(repeating: "\"", count: 3)),
          !configuration.contains(String(repeating: "'", count: 3)) else { return false }
    let name = "dictationAlwaysShowLiveTranscription"
    var section = ""
    var enabled: Bool?
    for raw in configuration.split(whereSeparator: \.isNewline) {
        let line = raw.prefix { $0 != "#" }.trimmingCharacters(in: .whitespaces)
        if line.hasPrefix("[") {
            section = line
            continue
        }
        let pair = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        guard pair.count == 2 else { continue }
        let key = pair[0].trimmingCharacters(in: .whitespaces)
        guard (section == "[desktop]" && key == name) ||
                (section.isEmpty && key == "desktop." + name) else { continue }
        let value = pair[1].trimmingCharacters(in: .whitespaces)
        guard enabled == nil, value == "true" || value == "false" else { return false }
        enabled = value == "true"
    }
    return enabled == true
}
