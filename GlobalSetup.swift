import AppKit

private var setupIsVisible = false

/// Call from a menu action or dispatch to the main queue after an event tap callback.
func showGlobalSetup() {
    guard !setupIsVisible else { return }
    setupIsVisible = true
    defer { setupIsVisible = false }

    let workspace = NSWorkspace.shared
    let title = localizedText("Set Up Global Dictation", "设置全局听写", "設定全域聽寫")
    guard let appURL = workspace.urlForApplication(withBundleIdentifier: "com.openai.codex") else {
        showSetupAlert(title: title, message: localizedText(
            "Install a ChatGPT desktop app version with a Single-tap shortcut under Settings → Voice → Dictation, then open this setup again.",
            "请安装提供「设置 → 语音 → 听写 → 单击快捷键」的 ChatGPT 桌面应用，再打开此设置。",
            "請安裝提供「設定 → 語音 → 聽寫 → 單擊快速鍵」的 ChatGPT 桌面 App，再開啟此設定。"))
        return
    }

    let openSettings = localizedText("Open ChatGPT Settings", "打开 ChatGPT 设置", "開啟 ChatGPT 設定")
    let choice = showSetupAlert(title: title, message: localizedText(
        "In ChatGPT, go to Settings → Voice → Dictation. Select Single-tap shortcut and press Control + Option + Shift + D (⌃⌥⇧D).\n\nThen open F5 in the menu bar and choose “In all apps.” In a text field, press the microphone F5 key once to start and again to finish.",
        "在 ChatGPT 中打开「设置 → 语音 → 听写」。点选「单击快捷键」，按下 Control + Option + Shift + D（⌃⌥⇧D）。\n\n然后打开菜单栏的 F5，选择「在所有应用中」。在输入框里按一下麦克风 F5 开始听写，再按一下结束。",
        "在 ChatGPT 中開啟「設定 → 語音 → 聽寫」。點選「單擊快速鍵」，按下 Control + Option + Shift + D（⌃⌥⇧D）。\n\n接著打開選單列的 F5，選擇「在所有 App 中」。在文字欄位裡按一下麥克風 F5 開始聽寫，再按一下結束。"),
                                primaryAction: openSettings)
    guard choice == .alertFirstButtonReturn else { return }
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = true
    workspace.open([URL(string: "codex://settings")!], withApplicationAt: appURL, configuration: configuration) { _, error in
        guard error != nil else { return }
        DispatchQueue.main.async {
            showSetupAlert(title: title, message: localizedText(
                "ChatGPT Settings could not open. Open ChatGPT and choose Settings → Voice → Dictation to set the Single-tap shortcut.",
                "未能打开 ChatGPT 设置。请手动打开 ChatGPT，在「设置 → 语音 → 听写」中设置「单击快捷键」。",
                "無法開啟 ChatGPT 設定。請手動打開 ChatGPT，在「設定 → 語音 → 聽寫」中設定「單擊快速鍵」。"))
        }
    }
}

@discardableResult
private func showSetupAlert(title: String, message: String, primaryAction: String? = nil) -> NSApplication.ModalResponse {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = message
    if let primaryAction {
        alert.addButton(withTitle: primaryAction)
        alert.addButton(withTitle: localizedText("Cancel", "取消", "取消")).keyEquivalent = "\u{1b}"
    } else {
        alert.addButton(withTitle: localizedText("OK", "好", "好"))
    }
    NSApp.activate(ignoringOtherApps: true)
    let response = alert.runModal()
    if NSApp.isActive { NSApp.hide(nil) }
    return response
}
