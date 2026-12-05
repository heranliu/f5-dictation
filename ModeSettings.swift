import AppKit

enum DictationMode: String {
    case scoped
    case global

    static var current: DictationMode {
        get {
            UserDefaults.standard.string(forKey: "dictationMode")
                .flatMap(DictationMode.init(rawValue:)) ?? .scoped
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "dictationMode") }
    }
}

/// Owns the menu bar item for the lifetime of the app.
final class ModeSettingsMenu: NSObject {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let scopedItem = NSMenuItem()
    private let globalItem = NSMenuItem()
    private let permissionItem = NSMenuItem()
    private let allowModeChange: (DictationMode) -> Bool
    private let openGlobalSettings: (() -> Void)?

    init(allowModeChange: @escaping (DictationMode) -> Bool = { _ in true },
         openGlobalSettings: (() -> Void)? = nil) {
        self.allowModeChange = allowModeChange
        self.openGlobalSettings = openGlobalSettings
        super.init()

        let appName = localizedText("F5 Dictation", "F5 听写", "F5 聽寫")
        statusItem.autosaveName = "F5Dictation"
        if let button = statusItem.button {
            button.title = "F5"
            button.image = NSImage(systemSymbolName: "mic", accessibilityDescription: nil)
            button.imagePosition = .imageLeading
            button.setAccessibilityLabel(appName)
        }
        let menu = NSMenu(title: appName)
        permissionItem.title = localizedText("Enable Accessibility…", "启用辅助功能…", "啟用輔助使用…")
        permissionItem.target = self
        permissionItem.action = #selector(openAccessibility)
        permissionItem.isHidden = true
        menu.addItem(permissionItem)
        let heading = menu.addItem(withTitle: localizedText("Dictation scope", "听写范围", "聽寫範圍"),
                                   action: nil, keyEquivalent: "")
        heading.isEnabled = false
        scopedItem.title = localizedText("Only in ChatGPT Web and Codex", "仅在 ChatGPT 网页和 Codex 中", "僅在 ChatGPT 網頁和 Codex 中")
        globalItem.title = localizedText("In all apps", "在所有应用中", "在所有 App 中")
        for item in [scopedItem, globalItem] {
            item.target = self
            item.action = #selector(selectMode(_:))
            menu.addItem(item)
        }
        menu.addItem(.separator())
        if openGlobalSettings != nil {
            let setup = menu.addItem(withTitle: localizedText("Set Up Global Dictation…", "设置全局听写…", "設定全域聽寫…"),
                                     action: #selector(openSettings), keyEquivalent: "")
            setup.target = self
        }
        let quit = menu.addItem(withTitle: localizedText("Quit F5 Dictation", "退出 F5 听写", "結束 F5 聽寫"),
                                action: #selector(quitApp), keyEquivalent: "")
        quit.target = self
        statusItem.menu = menu
        display(DictationMode.current)
    }

    @objc private func selectMode(_ sender: NSMenuItem) {
        let mode: DictationMode = sender === scopedItem ? .scoped : .global
        guard mode != DictationMode.current, allowModeChange(mode) else { return }
        DictationMode.current = mode
        display(mode)
    }

    private func display(_ mode: DictationMode) {
        scopedItem.state = mode == .scoped ? .on : .off
        globalItem.state = mode == .global ? .on : .off
        let title = mode == .scoped ? scopedItem.title : globalItem.title
        let detail = permissionItem.isHidden ? title : "\(title) · \(permissionItem.title)"
        statusItem.button?.toolTip = "\(statusItem.menu?.title ?? "F5") · \(detail)"
        statusItem.button?.setAccessibilityValue(detail)
    }

    @objc private func openSettings() { openGlobalSettings?() }
    func setListenerReady(_ ready: Bool) {
        permissionItem.isHidden = ready
        statusItem.button?.title = ready ? "F5" : "F5 !"
        display(DictationMode.current)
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
