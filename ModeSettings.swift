import AppKit

enum DictationMode: String {
    case scoped
    case global

    static var current: DictationMode { UserDefaults.standard.dictationMode }
}

extension UserDefaults {
    var showsMenuBarIcon: Bool {
        get { object(forKey: "showsMenuBarIcon") as? Bool ?? true }
        set { set(newValue, forKey: "showsMenuBarIcon") }
    }

    var dictationMode: DictationMode {
        get {
            string(forKey: "dictationMode").flatMap(DictationMode.init(rawValue:)) ?? .scoped
        }
        set { set(newValue.rawValue, forKey: "dictationMode") }
    }
}

/// Owns the menu bar item for the lifetime of the app.
final class ModeSettingsMenu: NSObject, NSMenuDelegate, NSApplicationDelegate, NSWindowDelegate {
    let menu = NSMenu()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let scopedItem = NSMenuItem()
    private let globalItem = NSMenuItem()
    private let permissionItem = NSMenuItem()
    private let pendingShortcutItem = NSMenuItem()
    private let statusSeparator = NSMenuItem.separator()
    private let defaults: UserDefaults
    private let globalShortcutReady: () -> Bool
    private let openGlobalSettings: (() -> Void)?
    private var settingsWindow: NSWindow?
    private weak var visibilityCheckbox: NSButton?
    private weak var scopePicker: NSPopUpButton?
    private weak var permissionButton: NSButton?

    var isIconVisible: Bool { statusItem.isVisible }

    init(defaults: UserDefaults = .standard, globalShortcutReady: @escaping () -> Bool,
         openGlobalSettings: (() -> Void)? = nil) {
        self.defaults = defaults
        self.globalShortcutReady = globalShortcutReady
        self.openGlobalSettings = openGlobalSettings
        super.init()

        let appName = localizedText("F5 Dictation", "F5 听写", "F5 聽寫")
        statusItem.autosaveName = "F5Dictation"
        if let button = statusItem.button {
            let symbol = NSImage(systemSymbolName: "waveform.and.mic", accessibilityDescription: nil)
                ?? NSImage(systemSymbolName: "waveform", accessibilityDescription: nil)
            button.image = symbol?.withSymbolConfiguration(.init(pointSize: 15, weight: .medium))
            button.image?.isTemplate = true
            button.imagePosition = .imageOnly
            button.setAccessibilityLabel(appName)
        }
        menu.title = appName
        menu.delegate = self
        permissionItem.title = localizedText("Enable Accessibility…", "启用辅助功能…", "啟用輔助使用…")
        permissionItem.target = self
        permissionItem.action = #selector(openAccessibility)
        permissionItem.isHidden = true
        menu.addItem(permissionItem)
        pendingShortcutItem.title = localizedText("Waiting for ChatGPT’s global shortcut", "等待 ChatGPT 的全局听写快捷键", "等待 ChatGPT 的全域聽寫快速鍵")
        pendingShortcutItem.isEnabled = false
        menu.addItem(pendingShortcutItem)
        menu.addItem(statusSeparator)

        let scopeTitle = localizedText("Dictation Scope", "听写范围", "聽寫範圍")
        let scopeItem = menu.addItem(withTitle: scopeTitle, action: nil, keyEquivalent: "")
        let choices = NSMenu(title: scopeTitle)
        scopeItem.submenu = choices
        scopedItem.title = localizedText("Only in ChatGPT Web and Codex", "仅在 ChatGPT 网页和 Codex 中", "僅在 ChatGPT 網頁和 Codex 中")
        globalItem.title = localizedText("In all apps", "在所有应用中", "在所有 App 中")
        for item in [scopedItem, globalItem] {
            item.target = self
            item.action = #selector(selectMode(_:))
            choices.addItem(item)
        }
        let settings = menu.addItem(withTitle: localizedText("Settings…", "设置…", "設定…"),
                                    action: #selector(showPreferences), keyEquivalent: ",")
        settings.target = self
        menu.addItem(.separator())
        let quit = menu.addItem(withTitle: localizedText("Quit F5 Dictation", "退出 F5 听写", "結束 F5 聽寫"),
                                action: #selector(quitApp), keyEquivalent: "")
        quit.target = self
        statusItem.menu = menu
        statusItem.isVisible = defaults.showsMenuBarIcon
        display(defaults.dictationMode)
    }

    @objc private func selectMode(_ sender: NSMenuItem) {
        let mode: DictationMode = sender === scopedItem ? .scoped : .global
        defaults.dictationMode = mode
        display(mode)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        display(defaults.dictationMode)
    }

    private func display(_ mode: DictationMode) {
        scopedItem.state = mode == .scoped ? .on : .off
        globalItem.state = mode == .global ? .on : .off
        pendingShortcutItem.isHidden = mode == .scoped || globalShortcutReady()
        statusSeparator.isHidden = permissionItem.isHidden && pendingShortcutItem.isHidden
        scopePicker?.selectItem(at: mode == .scoped ? 0 : 1)
        permissionButton?.isHidden = permissionItem.isHidden
        let title = mode == .scoped ? scopedItem.title : globalItem.title
        var details = [title]
        if !permissionItem.isHidden { details.append(permissionItem.title) }
        if !pendingShortcutItem.isHidden { details.append(pendingShortcutItem.title) }
        let detail = details.joined(separator: " · ")
        statusItem.button?.toolTip = "\(menu.title) · \(detail)"
        statusItem.button?.setAccessibilityValue(detail)
    }

    @objc private func openSettings() { openGlobalSettings?() }
    func setListenerReady(_ ready: Bool) {
        guard permissionItem.isHidden != ready else { return }
        permissionItem.isHidden = ready
        display(defaults.dictationMode)
        if let window = settingsWindow, let content = window.contentView {
            window.setContentSize(content.fittingSize)
        }
    }

    @objc private func changeVisibility(_ sender: NSButton) {
        defaults.showsMenuBarIcon = sender.state == .on
        statusItem.isVisible = defaults.showsMenuBarIcon
    }

    @objc private func changeScope(_ sender: NSPopUpButton) {
        selectMode(sender.indexOfSelectedItem == 0 ? scopedItem : globalItem)
    }

    @objc func showPreferences() {
        if settingsWindow == nil { settingsWindow = makeSettingsWindow() }
        visibilityCheckbox?.state = defaults.showsMenuBarIcon ? .on : .off
        display(defaults.dictationMode)
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private func makeSettingsWindow() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 180),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = localizedText("F5 Dictation Settings", "F5 听写设置", "F5 聽寫設定")
        window.isReleasedWhenClosed = false
        window.delegate = self

        let checkbox = NSButton(checkboxWithTitle: localizedText("Show icon in the menu bar", "在菜单栏显示图标", "在選單列顯示圖示"),
                                target: self, action: #selector(changeVisibility(_:)))
        visibilityCheckbox = checkbox
        let help = NSTextField(wrappingLabelWithString: localizedText(
            "F5 keeps working when the icon is hidden. Open F5 Dictation from Applications to return to Settings.",
            "隐藏图标后，F5 仍可听写。从「应用程序」打开「F5 听写」即可回到设置。",
            "隱藏圖示後，F5 仍可聽寫。從「應用程式」開啟「F5 聽寫」即可回到設定。"))
        help.textColor = .secondaryLabelColor
        help.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        let label = NSTextField(labelWithString: localizedText("Dictation scope", "听写范围", "聽寫範圍"))
        let picker = NSPopUpButton()
        picker.addItems(withTitles: [scopedItem.title, globalItem.title])
        picker.setAccessibilityLabel(label.stringValue)
        picker.target = self
        picker.action = #selector(changeScope(_:))
        scopePicker = picker
        let row = NSStackView(views: [label, picker])
        row.spacing = 12
        let permission = NSButton(title: permissionItem.title, target: self, action: #selector(openAccessibility))
        permission.isHidden = permissionItem.isHidden
        permissionButton = permission
        let divider = NSBox()
        divider.boxType = .separator
        let layout = NSStackView()
        layout.orientation = .vertical
        layout.alignment = .leading
        layout.spacing = 8
        layout.addArrangedSubview(row)
        if openGlobalSettings != nil {
            let title = localizedText("Set Up Global Dictation…", "设置全局听写…", "設定全域聽寫…")
            let setup = NSButton(title: title, target: self, action: #selector(openSettings))
            layout.addArrangedSubview(setup)
        }
        layout.addArrangedSubview(permission)
        layout.addArrangedSubview(divider)
        layout.setCustomSpacing(14, after: divider)
        layout.addArrangedSubview(checkbox)
        layout.addArrangedSubview(help)
        let content = NSView()
        content.addSubview(layout)
        layout.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            help.widthAnchor.constraint(equalToConstant: 350),
            divider.widthAnchor.constraint(equalTo: layout.widthAnchor),
            layout.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            layout.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            layout.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            layout.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20)
        ])
        window.contentView = content
        window.setContentSize(content.fittingSize)
        window.center()
        return window
    }

    func windowWillClose(_ notification: Notification) {
        settingsWindow = nil
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let event = NSAppleEventManager.shared().currentAppleEvent
        guard !isIconVisible, !CommandLine.arguments.contains("--upgrade"),
              event?.eventID == kAEOpenApplication,
              event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue != keyAELaunchedAsLogInItem else { return }
        showPreferences()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPreferences()
        return false
    }

    @objc private func openAccessibility() {
        let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(prompt)
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
    @objc private func quitApp() { NSApp.terminate(nil) }

}

func localizedText(_ english: String, _ simplified: String, _ traditional: String) -> String {
    let language = Locale.Language(identifier: Locale.preferredLanguages.first ?? "en")
    guard language.languageCode?.identifier == "zh" else { return english }
    return language.script?.identifier == "Hant" ? traditional : simplified
}
