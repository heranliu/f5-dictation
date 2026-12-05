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
    let message: String
    switch GlobalRelay.availability() {
    case .listenerInactive:
        message = localizedText(
            "ChatGPT’s single-tap shortcut is saved as ⌃⌥⇧D. Its listener is inactive. After your current work is finished, quit ChatGPT with ⌘Q and reopen it. If prompted, grant the permissions ChatGPT requests for dictation.",
            "ChatGPT 的单击快捷键已保存为 ⌃⌥⇧D，监听尚未启动。等当前任务结束后，按 ⌘Q 退出 ChatGPT，再重新打开。如果 ChatGPT 请求听写权限，请按系统提示完成。",
            "ChatGPT 的單擊快速鍵已儲存為 ⌃⌥⇧D，監聽尚未啟動。等目前工作結束後，按 ⌘Q 結束 ChatGPT，再重新開啟。如果 ChatGPT 要求聽寫權限，請依系統提示完成。")
    case .appClosed:
        message = localizedText(
            "Open ChatGPT desktop to use its global dictation shortcut.",
            "请打开 ChatGPT 桌面版，以使用它的全局听写快捷键。",
            "請開啟 ChatGPT 桌面版，以使用其全域聽寫快速鍵。")
    case .shortcutMissing:
        message = localizedText(
            "In ChatGPT, open Settings → Voice → Dictation and set Single-tap shortcut to Control + Option + Shift + D (⌃⌥⇧D).",
            "在 ChatGPT 中打开「设置 → 语音 → 听写」，将「单击快捷键」设为 Control + Option + Shift + D（⌃⌥⇧D）。",
            "在 ChatGPT 中開啟「設定 → 語音 → 聽寫」，將「單擊快速鍵」設為 Control + Option + Shift + D（⌃⌥⇧D）。")
    case .ready:
        message = localizedText(
            "ChatGPT’s global shortcut is ready. Choose “In all apps” under Dictation Scope. In a text field, tap the microphone key once to start and again to finish.",
            "ChatGPT 的全局快捷键已就绪。在「听写范围」中选择「在所有应用中」，然后在文本框里按一下麦克风键开始听写，再按一下结束。",
            "ChatGPT 的全域快速鍵已就緒。在「聽寫範圍」中選擇「在所有 App 中」，然後在文字欄位按一下麥克風鍵開始聽寫，再按一下結束。")
    }
    let choice = showSetupAlert(title: title, message: message, primaryAction: openSettings)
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
    let hasVisibleSettings = NSApp.windows.contains {
        $0 !== alert.window && $0.isVisible && $0.styleMask.contains(.titled)
    }
    if NSApp.isActive && !hasVisibleSettings { NSApp.hide(nil) }
    return response
}
