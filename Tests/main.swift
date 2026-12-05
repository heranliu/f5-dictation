import AppKit

var mode = DictationMode.scoped
var inScope = false
var relayAvailable = false
var globalPresses = 0
var setupRequests = 0
var composerPresses = 0
var key = MicrophoneKey()

func event(_ type: CGEventType, _ code: Int64 = 176, flags: CGEventFlags = [], repeatKey: Bool = false) -> Bool {
    key.consume(type: type, code: code, flags: flags, repeats: repeatKey) {
        mode.handlePress(scoped: {
            if inScope { composerPresses += 1 }
            return inScope
        }, global: {
            if relayAvailable { globalPresses += 1 }
            return relayAvailable
        }, needsSetup: { setupRequests += 1 })
    }
}

precondition(!event(.keyDown) && !event(.keyUp))
inScope = true
precondition(event(.keyDown) && event(.keyDown, repeatKey: true))
inScope = false
precondition(event(.keyUp) && composerPresses == 1)

mode = .global
relayAvailable = true
precondition(event(.keyDown) && event(.keyDown, repeatKey: true) && event(.keyUp))
precondition(event(.keyDown) && event(.keyUp) && globalPresses == 2)
precondition(!event(.keyDown, 96) && !event(.keyUp, 96))
precondition(!event(.keyDown, flags: .maskCommand) && !event(.keyUp))
relayAvailable = false
precondition(event(.keyDown) && event(.keyDown, repeatKey: true))
mode = .scoped
precondition(event(.keyUp) && !event(.keyDown) && !event(.keyUp))
precondition(globalPresses == 2 && composerPresses == 1 && setupRequests == 1)

func binding(_ json: String) -> Bool {
    GlobalRelay.matchesKeybindings(Data(json.utf8))
}
precondition(binding(#"[{"command":"globalDictationSingleTap","key":"Control+Shift+Option+D"}]"#))
precondition(!binding(#"[{"command":"globalDictationSingleTap","key":null}]"#))
precondition(!binding(#"[{"command":"globalDictationSingleTap","key":"Ctrl+Alt+Shift+E"}]"#))
precondition(!binding(#"[{"command":"globalDictationHold","key":"Ctrl+Alt+Shift+D"}]"#))
precondition(!binding(#"[{"command":"globalDictationHold","key":"Ctrl+Alt+Shift+D"},{"command":"globalDictationSingleTap","key":"Ctrl+Alt+Shift+D"}]"#))
precondition(!binding("[]") && !binding("invalid"))

func testGlobalMenuPreference() {
    let domain = "F5DictationTests." + UUID().uuidString
    let defaults = UserDefaults(suiteName: domain)!
    defer { defaults.removePersistentDomain(forName: domain) }

    var ready = false
    let settings = ModeSettingsMenu(defaults: defaults, globalShortcutReady: { ready })
    let menu = settings.menu
    let choices = menu.items.filter { $0.action == NSSelectorFromString("selectMode:") }
    precondition(choices.count == 2)
    let scoped = choices[0], global = choices[1]
    // The readiness note is informational and hidden in the default scoped mode.
    let notes = menu.items.filter { $0.action == nil && $0.isHidden && !$0.isSeparatorItem }
    precondition(notes.count == 1)
    let note = notes[0]
    precondition(scoped.state == .on && global.state == .off)

    menu.performActionForItem(at: menu.index(of: global))
    precondition(defaults.string(forKey: "dictationMode") == "global")
    precondition(global.state == .on && scoped.state == .off && !note.isHidden)

    ready = true
    menu.delegate?.menuNeedsUpdate?(menu)
    precondition(defaults.dictationMode == .global && global.state == .on && note.isHidden)

    ready = false
    menu.performActionForItem(at: menu.index(of: scoped))
    precondition(defaults.string(forKey: "dictationMode") == "scoped")
    precondition(scoped.state == .on && global.state == .off && note.isHidden)

    let preferences = menu.items.first { $0.action == NSSelectorFromString("showPreferences") }!
    menu.performActionForItem(at: menu.index(of: preferences))
    let title = localizedText("F5 Dictation Settings", "F5 听写设置", "F5 聽寫設定")
    let window = NSApp.windows.first { $0.title == title }!
    let stack = window.contentView!.subviews.compactMap { $0 as? NSStackView }.first!
    let checkbox = stack.arrangedSubviews.first as! NSButton
    precondition(defaults.showsMenuBarIcon && settings.isIconVisible && checkbox.state == .on)
    checkbox.performClick(nil)
    precondition(!defaults.showsMenuBarIcon && !settings.isIconVisible && window.isVisible)
    window.close()
    precondition(!window.isVisible)

    // Reopen the running accessory through the same AppKit callback as Finder.
    _ = settings.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false)
    let reopened = NSApp.windows.first { $0.title == title && $0.isVisible }!
    let reopenedStack = reopened.contentView!.subviews.compactMap { $0 as? NSStackView }.first!
    let restore = reopenedStack.arrangedSubviews.first as! NSButton
    precondition(restore.state == .off && !settings.isIconVisible && defaults.dictationMode == .scoped)
    restore.performClick(nil)
    precondition(defaults.showsMenuBarIcon && settings.isIconVisible && restore.state == .on)
    reopened.close()
}

NSApplication.shared.setActivationPolicy(.prohibited)
testGlobalMenuPreference()
print("Passed scope, two-tap routing, shortcut matching and native menu preference checks.")
