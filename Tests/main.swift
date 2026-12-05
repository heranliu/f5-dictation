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
print("Passed scope, two-tap routing, fallback and single-tap binding checks.")
