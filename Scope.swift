import AppKit
import ApplicationServices

// Check the origin supplied by the browser's accessibility interface.
func isChatGPTWebURL(_ url: URL) -> Bool {
    guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return false }
    return parts.scheme?.lowercased() == "https" && parts.host?.lowercased() == "chatgpt.com" &&
        (parts.port == nil || parts.port == 443) && parts.user == nil && parts.password == nil
}

private struct AXQuery {
    // One deadline for the entire key press, including unresponsive applications.
    private let deadline = DispatchTime.now().uptimeNanoseconds + 125_000_000

    var hasTime: Bool { DispatchTime.now().uptimeNanoseconds < deadline }

    private func prepare(_ element: AXUIElement) -> Bool {
        let now = DispatchTime.now().uptimeNanoseconds
        guard now < deadline else { return false }
        let remaining = Float(deadline - now) / 1_000_000_000
        return AXUIElementSetMessagingTimeout(element, min(remaining, 0.035)) == .success
    }
    func value(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        guard prepare(element) else { return nil }
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &result) == .success else { return nil }
        return result
    }
    func values(_ element: AXUIElement, _ keys: [String]) -> [Any] {
        guard prepare(element) else { return [] }
        var result: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, keys as CFArray, [], &result) == .success,
              let values = result as? [Any], values.count == keys.count else { return [] }
        return values
    }
    func children(_ element: AXUIElement) -> [AXUIElement] {
        value(element, "AXChildren") as? [AXUIElement] ?? []
    }
}

private func element(_ value: Any?) -> AXUIElement? {
    guard let value, CFGetTypeID(value as CFTypeRef) == AXUIElementGetTypeID() else { return nil }
    return (value as! AXUIElement)
}

private func urlValue(_ value: Any?) -> URL? {
    if let url = value as? URL { return url }
    if let text = value as? String { return URL(string: text) }
    return nil
}

private func isFocusedChatGPTPage(app: AXUIElement, window: AXUIElement, query: AXQuery) -> Bool {
    let document = urlValue(query.value(window, "AXDocument"))
    if let document, !isChatGPTWebURL(document) { return false }
    // A web page can expose child and embedded documents. The focused element must
    // belong to the visible ChatGPT page. Address fields and native controls have
    // no AXWebArea ancestor. Do not read a text field's value or the page content.
    var node = element(query.value(app, "AXFocusedUIElement"))
    var sawPage = false
    for _ in 0..<96 {
        guard let current = node, query.hasTime else { return false }
        if CFEqual(current, window) { return sawPage }
        let fields = query.values(current, ["AXRole", "AXParent"])
        guard fields.count == 2 else { return false }
        let role = fields[0] as? String
        if role == "AXWebArea" {
            guard let url = urlValue(query.value(current, "AXURL")), isChatGPTWebURL(url) else { return false }
            sawPage = true
            if document != nil { return true }
        }
        node = element(fields[1])
    }
    return false
}

private let viewNames: Set<String> = ["View", "视图", "查看", "檢視", "顯示"]
private let terminalNames: Set<String> = ["Open Terminal", "Open terminal", "打开终端", "打開終端機", "開啟終端機", "開啟終端"]

private func hasCodexTerminal(app: AXUIElement, query: AXQuery) -> Bool {
    // The desktop app enables this command for Codex local threads/Home even
    // with the sidebar hidden. Work and ordinary Chat conversations disable it.
    guard let bar = element(query.value(app, "AXMenuBar")),
          let view = query.children(bar).first(where: { viewNames.contains(query.value($0, "AXTitle") as? String ?? "") }) else { return false }
    for menu in query.children(view) {
        for item in query.children(menu) {
            let fields = query.values(item, ["AXTitle", "AXEnabled"])
            if fields.count == 2, let title = fields[0] as? String, terminalNames.contains(title),
               fields[1] as? Bool == true { return true }
        }
    }
    return false
}

private let codexModeNames: Set<String> = ["Switch mode, current mode: Codex", "切换模式，当前模式：Codex", "切換模式，目前模式：Codex"]
private let chatModeNames: Set<String> = ["Switch mode, current mode: ChatGPT", "切换模式，当前模式：ChatGPT", "切換模式，目前模式：ChatGPT"]
private let homeNames: Set<String> = ["Home", "首页", "主页", "首頁", "主頁"]
private let buttonRoles: Set<String> = ["AXButton", "AXMenuButton", "AXPopUpButton", "AXComboBox"]
private let skipRoles: Set<String> = ["AXArticle", "AXList", "AXTable", "AXOutline", "AXTextArea", "AXTextField", "AXStaticText", "AXMenu", "AXMenuBar", "AXImage"]

private func showsCodexHome(_ home: AXUIElement, query: AXQuery) -> Bool {
    // In some layouts the sidebar Home link has a visually hidden product label.
    var level = query.children(home)
    for _ in 0..<4 {
        var next: [AXUIElement] = []
        for child in level.prefix(15) where query.hasTime {
            let fields = query.values(child, ["AXTitle", "AXDescription", "AXRole"])
            guard fields.count == 3 else { continue }
            if fields.prefix(2).contains(where: { ($0 as? String) == "Codex" }) { return true }
            if fields[2] as? String == "AXStaticText", query.value(child, "AXValue") as? String == "Codex" { return true }
            next.append(contentsOf: query.children(child))
        }
        if next.isEmpty { break }
        level = next
    }
    return false
}

private func sidebarTarget(window: AXUIElement, query: AXQuery, includeChatGPT: Bool) -> DictationTarget? {
    var queue = [(window, false)]
    var index = 0
    while index < queue.count, index < 320, query.hasTime {
        let (node, inSidebar) = queue[index]
        index += 1
        let fields = query.values(node, ["AXRole", "AXDOMIdentifier"])
        guard fields.count == 2, let role = fields[0] as? String, !skipRoles.contains(role) else { continue }
        let sidebar = inSidebar || (fields[1] as? String == "app-shell-sidebar")
        if buttonRoles.contains(role) || role == "AXLink" {
            if sidebar {
                let names = Set(query.values(node, ["AXTitle", "AXDescription"]).compactMap { $0 as? String })
                if buttonRoles.contains(role) {
                    if !codexModeNames.isDisjoint(with: names) { return .codex }
                    if includeChatGPT, !chatModeNames.isDisjoint(with: names) { return .chat }
                }
                if role == "AXLink", !homeNames.isDisjoint(with: names), showsCodexHome(node, query: query) { return .codex }
            }
            continue
        }
        queue.append(contentsOf: query.children(node).prefix(64).map { ($0, sidebar) })
    }
    return nil
}

// Inspect structural classes on the focus path. Do not read the user's draft.
private func focusedDesktopComposer(app: AXUIElement, query: AXQuery) -> Bool {
    var node = element(query.value(app, "AXFocusedUIElement"))
    var inEditor = false
    for _ in 0..<40 {
        guard let current = node, query.hasTime else { return false }
        let fields = query.values(current, ["AXRole", "AXDOMClassList", "AXParent"])
        guard fields.count == 3, let role = fields[0] as? String, role != "AXWindow" else { return false }
        let classes = fields[1] as? [String] ?? []
        if role == "AXTextArea" && classes.contains("ProseMirror") { inEditor = true }
        if inEditor && classes.contains(where: { $0.contains("--thread-composer-") }) { return true }
        node = element(fields[2])
    }
    return false
}

// A finish action may only press the explicit dictation control of the original
// window or web area. The caller keeps that identity across focus changes.
func finishComposerDictation(in original: AXUIElement, target: DictationTarget) -> Bool {
    let query = AXQuery()
    if target == .web {
        guard query.value(original, "AXRole") as? String == "AXWebArea",
              let url = urlValue(query.value(original, "AXURL")), isChatGPTWebURL(url) else { return false }
    }
    let stopNames: Set<String> = ["Stop dictation", "停止听写", "停止聽寫"]
    var queue = [original]
    var index = 0
    while index < queue.count, index < 420, query.hasTime {
        let current = queue[index]
        index += 1
        let fields = query.values(current, ["AXRole", "AXDOMIdentifier"])
        guard fields.count == 2, let role = fields[0] as? String, !skipRoles.contains(role),
              fields[1] as? String != "app-shell-sidebar" else { continue }
        if role == "AXButton" {
            let labels = query.values(current, ["AXTitle", "AXDescription", "AXEnabled"])
            if labels.count == 3, labels[2] as? Bool == true,
               labels.prefix(2).contains(where: { stopNames.contains($0 as? String ?? "") }) {
                return AXUIElementPerformAction(current, kAXPressAction as CFString) == .success
            }
        } else if !buttonRoles.contains(role) && role != "AXLink" {
            queue.append(contentsOf: query.children(current).prefix(64))
        }
    }
    return false
}

func targetShortcut(includeChatGPT: Bool = false) -> DictationTarget? {
    guard let application = NSWorkspace.shared.frontmostApplication else { return nil }
    let target = targetShortcut(in: application, includeChatGPT: includeChatGPT)
    guard let target, NSWorkspace.shared.frontmostApplication?.processIdentifier == application.processIdentifier else { return nil }
    return target
}

// Also used by read-only diagnostics for an already-open app, without changing focus.
func targetShortcut(in application: NSRunningApplication, includeChatGPT: Bool = false) -> DictationTarget? {
    guard let bundle = application.bundleIdentifier, ["com.openai.codex", "com.google.Chrome", "com.apple.Safari"].contains(bundle) else { return nil }
    let query = AXQuery()
    let app = AXUIElementCreateApplication(application.processIdentifier)
    guard let window = element(query.value(app, "AXFocusedWindow")),
          query.value(window, "AXSubrole") as? String == "AXStandardWindow",
          (query.value(window, "AXSheets") as? [AXUIElement])?.isEmpty != false else { return nil }

    let target: DictationTarget
    if bundle == "com.openai.codex" {
        if hasCodexTerminal(app: app, query: query) {
            target = .codex
        } else if includeChatGPT, focusedDesktopComposer(app: app, query: query) {
            // The shared desktop composer also works with the sidebar collapsed.
            target = .chat
        } else if let found = sidebarTarget(window: window, query: query, includeChatGPT: includeChatGPT) {
            target = found
        } else {
            return nil
        }
    } else {
        guard isFocusedChatGPTPage(app: app, window: window, query: query) else { return nil }
        target = .web
    }
    guard let latestWindow = element(query.value(app, "AXFocusedWindow")), CFEqual(window, latestWindow), query.hasTime else { return nil }
    return target
}
