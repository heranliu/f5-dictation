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
    func canPress(_ element: AXUIElement) -> Bool {
        guard prepare(element) else { return false }
        var names: CFArray?
        return AXUIElementCopyActionNames(element, &names) == .success &&
            (names as? [String])?.contains(kAXPressAction as String) == true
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
private let chatModeNames: Set<String> = [
    "Switch mode, current mode: ChatGPT", "切换模式，当前模式：ChatGPT", "切換模式，目前模式：ChatGPT",
    "Switch mode, current mode: ChatGPT Work", "切换模式，当前模式：ChatGPT 工作", "切換模式，目前模式：ChatGPT 工作"
]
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

enum ComposerButtonAction: Equatable {
    case start, stop
}

private let desktopButtonNames: [String: ComposerButtonAction] = [
    "Dictate": .start, "听写": .start, "聽寫": .start,
    "Stop dictation": .stop, "停止听写": .stop, "停止聽寫": .stop
]

private func buttonAction(_ button: AXUIElement, query: AXQuery) -> ComposerButtonAction? {
    let fields = query.values(button, ["AXRole", "AXEnabled", "AXTitle", "AXDescription"])
    guard fields.count == 4, fields[0] as? String == "AXButton", fields[1] as? Bool == true else { return nil }
    // Electron's native AXDescription supplies the accessible name for an icon
    // button. If it has a visible title as well, both must name the same action.
    let labels = fields.suffix(2).compactMap { $0 as? String }.filter { !$0.isEmpty }
    guard let first = labels.first, let action = desktopButtonNames[first],
          labels.allSatisfy({ desktopButtonNames[$0] == action }), query.canPress(button) else { return nil }
    return action
}

private func frontmostChatWindow(_ window: AXUIElement, query: AXQuery) -> AXUIElement? {
    guard let owner = NSWorkspace.shared.frontmostApplication, owner.bundleIdentifier == "com.openai.codex" else { return nil }
    let app = AXUIElementCreateApplication(owner.processIdentifier)
    guard let current = element(query.value(app, "AXFocusedWindow")), CFEqual(current, window),
          query.value(window, "AXSubrole") as? String == "AXStandardWindow",
          (query.value(window, "AXSheets") as? [AXUIElement])?.isEmpty != false else { return nil }
    return app
}

private func hitAtCenter(_ button: AXUIElement, query: AXQuery) -> Bool {
    let geometry = query.values(button, ["AXPosition", "AXSize", "AXHidden"])
    guard geometry.count == 3, geometry[2] as? Bool != true,
          CFGetTypeID(geometry[0] as CFTypeRef) == AXValueGetTypeID(),
          CFGetTypeID(geometry[1] as CFTypeRef) == AXValueGetTypeID() else { return false }
    var point = CGPoint.zero, size = CGSize.zero
    guard AXValueGetValue(geometry[0] as! AXValue, .cgPoint, &point),
          AXValueGetValue(geometry[1] as! AXValue, .cgSize, &size), size.width > 0, size.height > 0 else { return false }
    var hit: AXUIElement?
    let system = AXUIElementCreateSystemWide()
    AXUIElementSetMessagingTimeout(system, 0.025)
    guard AXUIElementCopyElementAtPosition(system, Float(point.x + size.width / 2),
                                          Float(point.y + size.height / 2), &hit) == .success else { return false }
    // Electron may expose the microphone's image as the hit element.
    for _ in 0..<12 {
        guard let current = hit, query.hasTime else { return false }
        if CFEqual(current, button) { return true }
        hit = element(query.value(current, "AXParent"))
    }
    return false
}

func desktopDictationAction(of button: AXUIElement) -> ComposerButtonAction? {
    let query = AXQuery()
    guard let window = element(query.value(button, "AXWindow")),
          frontmostChatWindow(window, query: query) != nil,
          let action = buttonAction(button, query: query),
          action == .stop || hitAtCenter(button, query: query) else { return nil }
    return action
}

private func isComposerContainer(_ classes: Any) -> Bool {
    (classes as? [String] ?? []).contains { $0.contains("--thread-composer-") }
}

private func isDesktopPage(_ node: AXUIElement, query: AXQuery) -> Bool {
    guard let url = urlValue(query.value(node, "AXURL")) else { return false }
    return url.scheme == "app" && url.host == "-"
}

private let previewShowNames: Set<String> = [
    "Show live transcription", "显示实时转写文本", "顯示即時轉錄文字"
]
private let previewHideNames: Set<String> = [
    "Hide live transcription", "隐藏实时转写文本", "隱藏即時轉錄文字"
]
private let previewHintNames: Set<String> = [
    "Click to see live transcription", "点击查看实时转写文本", "點選即可查看即時轉錄文字"
]

private func controlName(_ node: AXUIElement, query: AXQuery) -> String? {
    let fields = query.values(node, ["AXEnabled", "AXHidden", "AXTitle", "AXDescription"])
    guard fields.count == 4, fields[0] as? Bool == true, fields[1] as? Bool != true else { return nil }
    let labels = fields.suffix(2).compactMap { $0 as? String }.filter { !$0.isEmpty }
    guard let first = labels.first, labels.allSatisfy({ $0 == first }) else { return nil }
    return first
}

private func previewIsOn(_ node: AXUIElement, query: AXQuery) -> Bool? {
    guard query.value(node, "AXRole") as? String == "AXCheckBox",
          let name = controlName(node, query: query), previewShowNames.contains(name) || previewHideNames.contains(name),
          let state = query.value(node, "AXValue") as? NSNumber else { return nil }
    if previewHideNames.contains(name) || state.intValue == 1 { return true }
    return state.intValue == 0 ? false : nil
}

private enum ControlSearch { case routing, stopOnly, preview }
private struct DesktopControls {
    var starts: [(AXUIElement, Bool)] = []
    var stops: [AXUIElement] = []
    var toggles: [AXUIElement] = []
    var hints: [AXUIElement] = []

    func preferred() -> (button: AXUIElement, action: ComposerButtonAction)? {
        if !stops.isEmpty { return stops.count == 1 ? (stops[0], .stop) : nil }
        let near = starts.filter { $0.1 }
        let candidates = near.isEmpty ? starts : near
        guard candidates.count == 1 else { return nil }
        return (candidates[0].0, .start)
    }
}

// The editor and recording popup may coexist with another copy of the composer
// in the same accessibility tree. Inspect the whole native page before choosing.
private func desktopControls(_ window: AXUIElement, focus: AXUIElement? = nil,
                             search: ControlSearch, query: AXQuery) -> DesktopControls? {
    var result = DesktopControls()
    var queue = [(window, false, false, false)], index = 0
    while index < queue.count, index < 1400, query.hasTime {
        let (node, insidePage, insideComposer, nearFocus) = queue[index]
        index += 1
        let fields = query.values(node, ["AXRole", "AXDOMIdentifier", "AXDOMClassList", "AXSubrole"])
        guard fields.count == 4, let role = fields[0] as? String, !skipRoles.contains(role),
              role != "AXLink", role != "AXSheet", fields[3] as? String != "AXDialog",
              fields[1] as? String != "app-shell-sidebar" else { continue }
        let page: Bool
        if role == "AXWebArea" {
            guard !insidePage, isDesktopPage(node, query: query) else { continue }
            page = true
        } else { page = insidePage }
        let composer = insideComposer || (page && isComposerContainer(fields[2]))
        let focused = nearFocus || focus.map { CFEqual($0, node) } == true
        if role == "AXButton" {
            guard page, let name = controlName(node, query: query) else { continue }
            if desktopButtonNames[name] == .stop, query.canPress(node) {
                result.stops.append(node)
            } else if search == .routing, composer, desktopButtonNames[name] == .start,
                      hitAtCenter(node, query: query), query.canPress(node) {
                result.starts.append((node, focused))
            } else if search == .preview, previewHintNames.contains(name), hitAtCenter(node, query: query) {
                result.hints.append(node)
            }
        } else if role == "AXCheckBox" {
            if page, search == .preview, previewIsOn(node, query: query) != nil { result.toggles.append(node) }
        } else if !buttonRoles.contains(role) {
            queue.append(contentsOf: query.children(node).prefix(96).map { ($0, page, composer, focused) })
        }
    }
    return index == queue.count && query.hasTime ? result : nil
}

private func focusedComposer(_ app: AXUIElement, query: AXQuery) -> (allowed: Bool, nearest: AXUIElement?) {
    var focus = element(query.value(app, "AXFocusedUIElement")), nearest: AXUIElement?
    var page = false
    for _ in 0..<56 {
        guard let node = focus, query.hasTime else { break }
        let fields = query.values(node, ["AXRole", "AXDOMClassList", "AXParent", "AXSubrole"])
        guard fields.count == 4, let role = fields[0] as? String, role != "AXWindow" else { break }
        if role == "AXSheet" || fields[3] as? String == "AXDialog" { return (false, nil) }
        if role == "AXWebArea" {
            guard !page, isDesktopPage(node, query: query) else { return (false, nil) }
            page = true
        } else if !page, nearest == nil, isComposerContainer(fields[1]) { nearest = node }
        focus = element(fields[2])
    }
    return (true, page ? nearest : nil)
}

func desktopDictationControl(in window: AXUIElement) -> (button: AXUIElement, action: ComposerButtonAction)? {
    let query = AXQuery()
    guard let app = frontmostChatWindow(window, query: query) else { return nil }
    let focus = focusedComposer(app, query: query)
    guard focus.allowed, let controls = desktopControls(window, focus: focus.nearest, search: .routing, query: query),
          frontmostChatWindow(window, query: query) != nil else { return nil }
    return controls.preferred()
}

// May be queried for the original background window to finish a session the
// utility started. Stop is distinct from Cancel, Stop generating, and Send.
func desktopStopControl(in window: AXUIElement) -> AXUIElement? {
    let query = AXQuery()
    var pid: pid_t = 0
    guard AXUIElementGetPid(window, &pid) == .success,
          NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.openai.codex",
          query.value(window, "AXSubrole") as? String == "AXStandardWindow",
          (query.value(window, "AXSheets") as? [AXUIElement])?.isEmpty != false,
          let controls = desktopControls(window, search: .stopOnly, query: query), controls.stops.count == 1 else { return nil }
    let stop = controls.stops[0]
    guard let owner = element(query.value(stop, "AXWindow")), CFEqual(owner, window),
          buttonAction(stop, query: query) == .stop else { return nil }
    return stop
}

func showDesktopLivePreview(in window: AXUIElement) -> Bool {
    let query = AXQuery()
    guard frontmostChatWindow(window, query: query) != nil,
          let controls = desktopControls(window, search: .preview, query: query),
          controls.stops.count == 1, controls.toggles.count == 1 else { return false }
    let stop = controls.stops[0], toggle = controls.toggles[0]
    guard let isOn = previewIsOn(toggle, query: query) else { return false }
    if isOn { return true }
    let hint = controls.hints.count == 1 ? controls.hints[0] : nil
    let button = hint ?? toggle
    guard frontmostChatWindow(window, query: query) != nil,
          let owner = element(query.value(button, "AXWindow")), CFEqual(owner, window),
          buttonAction(stop, query: query) == .stop, query.canPress(button),
          hint == nil || (previewHintNames.contains(controlName(button, query: query) ?? "") && hitAtCenter(button, query: query)),
          previewIsOn(toggle, query: query) == false else { return false }
    return AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
}

// A finish action may only press the explicit dictation control of the original
// window or web area. The caller keeps that identity across focus changes.
func finishComposerDictation(in original: AXUIElement, target: DictationTarget) -> Bool {
    if target != .web {
        guard let stop = desktopStopControl(in: original) else { return false }
        return AXUIElementPerformAction(stop, kAXPressAction as CFString) == .success
    }
    let query = AXQuery()
    guard query.value(original, "AXRole") as? String == "AXWebArea",
          let url = urlValue(query.value(original, "AXURL")), isChatGPTWebURL(url) else { return false }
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
