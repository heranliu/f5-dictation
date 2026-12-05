import AppKit

let web = DictationRoute.composer(20, .web, AXUIElementCreateApplication(20))
let chat = DictationRoute.composer(30, .chat, AXUIElementCreateApplication(30))
let codex = DictationRoute.composer(30, .codex, AXUIElementCreateApplication(30))
var mode = DictationMode.scoped
var composer: DictationRoute?
var recording: Bool? = false
var stopControl = false
var overlay = false
var available = true
var time: TimeInterval = 0
var sent = [DictationRoute]()
var finished = [DictationRoute]()
var setupRequests = 0
var key = MicrophoneKey()
var router = DictationRouter()

func event(_ type: CGEventType, _ code: Int64 = 176, flags: CGEventFlags = [], repeatKey: Bool = false) -> Bool {
    key.consume(type: type, code: code, flags: flags, repeats: repeatKey) {
        time += 2
        return router.press(mode: mode, composer: composer, now: time, recording: { _ in recording },
                            finishComposer: { prior in
            guard case .composer = prior, stopControl else { return false }
            finished.append(prior)
            return true
        }, globalRecorderVisible: { overlay }, send: { route in
            if route == .global && !available { return false }
            sent.append(route)
            return true
        }, needsSetup: { setupRequests += 1 })
    }
}

func tap() { precondition(event(.keyDown) && event(.keyUp)) }
precondition(!event(.keyDown) && !event(.keyUp))
composer = codex
precondition(event(.keyDown) && event(.keyDown, repeatKey: true))
composer = nil
precondition(event(.keyUp) && sent == [codex])
mode = .global
tap()
tap()
precondition(sent.suffix(2) == [.global, .global])
precondition(!event(.keyDown, 96) && !event(.keyUp, 96))
precondition(!event(.keyDown, flags: .maskCommand) && !event(.keyUp))

// The global relay can be unavailable while a conversation's own dictation works.
available = false
composer = web
tap()
tap()
composer = chat
tap()
precondition(sent.suffix(3) == [web, web, chat] && setupRequests == 0)

// Stop the original conversation directly after a focus change.
recording = true
stopControl = true
composer = nil
let previousCount = sent.count
tap()
precondition(finished == [chat] && sent.count == previousCount)
recording = false
stopControl = false
tap()
precondition(setupRequests == 1)

available = true
tap()
composer = codex
recording = true
overlay = true
tap()
precondition(sent.last == .global)
overlay = false
recording = false
tap()
precondition(sent.last == codex)

// Finishing or cancelling in ChatGPT clears the ownership hint on the next F5.
composer = nil
tap()
precondition(sent.last == .global)
composer = web
tap()
precondition(sent.last == web)
let beforeSwitch = sent.count
recording = true
composer = chat
tap()
precondition(sent.count == beforeSwitch) // Never toggle the new app while the browser is recording.
recording = false
tap()
precondition(sent.last == chat)

// An active microphone without the global overlay is ambiguous, e.g. the
// recording UI is a pet panel. Do not start the foreground composer on that tap.
composer = nil
tap()
composer = web
recording = true
overlay = false
let beforeUnidentifiedRecorder = sent.count
tap()
precondition(sent.count == beforeUnidentifiedRecorder)
recording = false
tap()
precondition(sent.last == web)

func testDesktopButtonPress() {
    let first = AXUIElementCreateApplication(191)
    let replacement = AXUIElementCreateApplication(192)
    var hits = [AXUIElement]()
    var searches = 0
    var current: ComposerButtonAction? = .start
    var replacementAction: ComposerButtonAction = .start
    func action(of button: AXUIElement) -> ComposerButtonAction? {
        CFEqual(button, first) ? current : replacementAction
    }
    func rediscover() -> DesktopDictationButton? {
        searches += 1
        return (replacement, replacementAction)
    }
    var start = DesktopButtonPress(match: (first, .start))
    precondition(!start.perform(only: .stop, recheck: action, rediscover: rediscover, press: { button, _ in hits.append(button) }))
    precondition(start.perform(recheck: action, rediscover: rediscover, press: { button, _ in hits.append(button) }))
    precondition(start.perform(recheck: action, rediscover: rediscover, press: { button, _ in hits.append(button) }))
    precondition(hits.count == 1 && CFEqual(hits[0], first) && searches == 0)

    // React replaced the node. Only retry discovery before dispatch and only
    // when the replacement still represents the very same requested action.
    var stale = DesktopButtonPress(match: (first, .start))
    current = nil
    precondition(stale.perform(recheck: action, rediscover: rediscover, press: { button, _ in hits.append(button) }))
    precondition(hits.count == 2 && CFEqual(hits[1], replacement) && searches == 1)

    var lostStop = DesktopButtonPress(match: (first, .stop))
    current = .start
    precondition(lostStop.perform(only: .stop, recheck: action, rediscover: rediscover, press: { button, _ in hits.append(button) }))
    precondition(hits.count == 2 && searches == 2 && lostStop.consumed)
    var stop = DesktopButtonPress(match: (first, .stop))
    replacementAction = .stop
    current = .stop
    precondition(stop.perform(only: .stop, recheck: action, rediscover: rediscover, press: { button, _ in hits.append(button) }))
    precondition(hits.count == 3 && CFEqual(hits[2], first))
    var absent = DesktopButtonPress(match: nil)
    precondition(!absent.perform(recheck: action, rediscover: rediscover, press: { button, _ in hits.append(button) }))
    precondition(searches == 2 && hits.count == 3)
}

testDesktopButtonPress()

func testOwnedDesktopRecording() {
    var phase = DesktopRecordingPhase(began: 10)
    func next(_ now: TimeInterval, stop: Bool, mic: Bool?, idle: Bool, focused: Bool = true) -> DesktopFinishStep {
        phase.next(now: now, hasStop: stop, inputActive: mic, visibleIdle: idle, inOriginalWindow: focused)
    }
    // For a fast double press the renderer may still expose the old idle button.
    precondition(next(10.1, stop: false, mic: false, idle: true) == .wait)
    precondition(next(10.3, stop: true, mic: false, idle: true) == .stop)
    // A duplicate idle composer cannot restart an active recording.
    precondition(next(15, stop: false, mic: true, idle: true) == .wait)
    precondition(next(15, stop: true, mic: true, idle: true) == .stop)
    precondition(next(15, stop: true, mic: true, idle: false, focused: false) == .stop)
    // A manually ended session must release the next key when input is idle.
    precondition(next(15, stop: false, mic: false, idle: true) == .released)
    precondition(next(15, stop: false, mic: false, idle: false, focused: false) == .released)
    precondition(next(15, stop: false, mic: nil, idle: false, focused: false) == .retire)
    phase.stopSent = 15
    precondition(next(15.1, stop: true, mic: true, idle: false) == .wait)
    precondition(next(16, stop: false, mic: true, idle: true) == .wait)
    phase.stopAcknowledged = true
    precondition(next(16, stop: false, mic: true, idle: true) == .released)
    precondition(next(16, stop: true, mic: true, idle: true) == .stop)
}
testOwnedDesktopRecording()

precondition(desktopPreviewEnabled(in: "[desktop]\ndictationAlwaysShowLiveTranscription = true"))
precondition(!desktopPreviewEnabled(in: "[desktop]\ndictationAlwaysShowLiveTranscription = false"))
precondition(!desktopPreviewEnabled(in: "[other]\ndictationAlwaysShowLiveTranscription = true"))
precondition(!desktopPreviewEnabled(in: "[desktop]\n"))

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
    var setupCalls = 0
    let settings = ModeSettingsMenu(defaults: defaults, globalShortcutReady: { ready },
                                    openGlobalSettings: { setupCalls += 1 })
    let menu = settings.menu
    let scope = menu.items.first { $0.submenu != nil }!
    let scopeMenu = scope.submenu!
    let choices = scopeMenu.items
    precondition(choices.count == 2 && choices.allSatisfy { $0.action == NSSelectorFromString("selectMode:") })
    let scoped = choices[0], global = choices[1]
    let preferences = menu.items.first { $0.action == NSSelectorFromString("showPreferences") }!
    let quit = menu.items.first { $0.action == NSSelectorFromString("quitApp") }!
    let permission = menu.items.first { $0.action == NSSelectorFromString("openAccessibility") }!
    let note = menu.items.first { $0.action == nil && $0.submenu == nil && !$0.isSeparatorItem }!
    let separators = menu.items.filter(\.isSeparatorItem)
    precondition(separators.count == 2)
    let alertSeparator = separators[0]
    let normalRows = [scope, preferences, separators[1], quit]
    func visibleRows() -> [NSMenuItem] { menu.items.filter { !$0.isHidden } }

    settings.setListenerReady(true)
    precondition(visibleRows() == normalRows && [scope, preferences, quit].allSatisfy(\.isEnabled))
    precondition(preferences.keyEquivalent == "," && preferences.keyEquivalentModifierMask.contains(.command))
    precondition(scoped.state == .on && global.state == .off && defaults.dictationMode == .scoped)
    settings.setListenerReady(false)
    precondition(visibleRows() == [permission, alertSeparator] + normalRows)
    scopeMenu.performActionForItem(at: scopeMenu.index(of: global))
    precondition(defaults.string(forKey: "dictationMode") == "global" && global.state == .on && scoped.state == .off)
    precondition(visibleRows() == [permission, note, alertSeparator] + normalRows && !note.isEnabled)
    settings.setListenerReady(true)
    precondition(visibleRows() == [note, alertSeparator] + normalRows)
    ready = true
    menu.delegate?.menuNeedsUpdate?(menu)
    precondition(visibleRows() == normalRows && defaults.dictationMode == .global)

    func control(_ action: String, in view: NSView) -> NSControl? {
        if let item = view as? NSControl, item.action == NSSelectorFromString(action) { return item }
        for child in view.subviews {
            if let match = control(action, in: child) { return match }
        }
        return nil
    }
    menu.performActionForItem(at: menu.index(of: preferences))
    let title = localizedText("F5 Dictation Settings", "F5 听写设置", "F5 聽寫設定")
    let window = NSApp.windows.first { $0.title == title && $0.isVisible }!
    let content = window.contentView!
    let picker = control("changeScope:", in: content) as! NSPopUpButton
    precondition(picker.itemTitles == choices.map(\.title) && picker.indexOfSelectedItem == 1)
    ready = false
    scopeMenu.performActionForItem(at: scopeMenu.index(of: scoped))
    precondition(picker.indexOfSelectedItem == 0 && defaults.dictationMode == .scoped && visibleRows() == normalRows)
    let setup = control("openSettings", in: content) as! NSButton
    precondition(!setup.isHidden && setup.isEnabled)
    setup.performClick(nil)
    precondition(setupCalls == 1 && defaults.dictationMode == .scoped && window.isVisible)
    picker.selectItem(at: 1)
    precondition(picker.sendAction(picker.action, to: picker.target))
    precondition(defaults.dictationMode == .global && global.state == .on && scoped.state == .off)
    precondition(visibleRows() == [note, alertSeparator] + normalRows)

    let checkbox = control("changeVisibility:", in: content) as! NSButton
    precondition(defaults.showsMenuBarIcon && settings.isIconVisible && checkbox.state == .on)
    checkbox.performClick(nil)
    precondition(!defaults.showsMenuBarIcon && !settings.isIconVisible && window.isVisible)
    window.close()
    precondition(!window.isVisible)

    // Reopen the running accessory through the same AppKit callback as Finder.
    _ = settings.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false)
    let reopened = NSApp.windows.first { $0.title == title && $0.isVisible }!
    let restore = control("changeVisibility:", in: reopened.contentView!) as! NSButton
    let reopenedPicker = control("changeScope:", in: reopened.contentView!) as! NSPopUpButton
    precondition(restore.state == .off && !settings.isIconVisible && defaults.dictationMode == .global)
    precondition(reopenedPicker.indexOfSelectedItem == 1)
    restore.performClick(nil)
    precondition(defaults.showsMenuBarIcon && settings.isIconVisible && restore.state == .on)
    reopened.close()
}

NSApplication.shared.setActivationPolicy(.prohibited)
testGlobalMenuPreference()
print("Passed scope, two-tap routing, shortcut matching and native menu preference checks.")
