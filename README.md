<img src="Resources/AppIcon.png" width="80" height="80" alt="">

# F5 Dictation

English · [简体中文](README.zh-CN.md)

Use the microphone key on your Mac to dictate into ChatGPT or Codex. **Tap once to speak. Tap again to leave the transcript in the text box, ready to edit.**

We built F5 Dictation because ChatGPT needed fewer corrections than macOS Dictation when we spoke our prompts. This small menu bar app gives ChatGPT’s own dictation the key you already reach for. You can also use it to write in Notes, Mail, and other apps.

**[Download F5 Dictation 1.2.5 for Mac (.dmg)](https://github.com/heranliu/f5-dictation/releases/download/v1.2.5/F5-Dictation-1.2.5.dmg)** · [Release notes](https://github.com/heranliu/f5-dictation/releases/tag/v1.2.5)

macOS 13 or later · Apple silicon and Intel · Apple keyboard with a microphone key

## Installation and updates

### First install

1. Open the DMG and drag **F5 听写** to **Applications**. Finder uses the same app name in both languages.
2. Open the app from Applications. Version 1.2.5 is self-signed and has not been notarized by Apple. If macOS says it cannot verify the developer and you trust this release, go to **System Settings → Privacy & Security** and choose **Open Anyway** for F5 Dictation. [Apple’s first-launch guide](https://support.apple.com/en-us/102445)
3. Click the waveform icon in the menu bar and choose **Enable Accessibility…**. In **System Settings → Privacy & Security → Accessibility**, turn on **F5 听写**. In a ChatGPT or Codex message box, tap the microphone key to start dictating and tap it again to finish.

### Upgrade from 1.2.4 to 1.2.5

1. Quit F5 Dictation from its menu. Open the 1.2.5 DMG, drag **F5 听写** to **Applications**, choose **Replace**, and open the new copy from Applications.
2. Expect to grant Accessibility once more. Version 1.2.5 introduces the project’s fixed signing certificate. If the switch is already on but F5 still starts macOS Dictation, remove the old **F5 听写** entry with **−**, add `/Applications/F5 听写.app` with **+**, and enable it. The same steps apply to older releases.

### Later updates from 1.2.5 onward

Quit F5 Dictation, replace the copy in Applications with the app from the new DMG, and reopen it. Releases signed with the same project certificate should retain Accessibility permission. Try F5 in a message box before changing any settings.

Your Mac verifies the signature using the public key in the certificate bundled with the app. This check requires no certificate installation or connection to the maintainer’s Mac. The private signing key stays with the maintainer. On macOS 27.2.1, two different builds signed with the same certificate shared a single Accessibility grant. A build signed with a different certificate of the same name was denied.

## Choose where F5 works

Open **Dictation Scope** in the F5 menu. The checkmark shows your saved choice.

| Where you press the microphone key | Only in ChatGPT Web and Codex (default) | In all apps |
| --- | --- | --- |
| ChatGPT conversation in Chrome or Safari | Dictate into the message box | Dictate into the message box |
| Recognized Codex view in the desktop app | Start or finish Codex dictation | Use the conversation’s dictation |
| A recognized ChatGPT or Work conversation in the desktop app | Keep the usual macOS action | Use the conversation’s dictation |
| A text field in another app or website | Keep the usual macOS action | Insert the finished transcript using ChatGPT desktop |

**Set up global dictation.** In ChatGPT desktop, go to **Settings → Voice → Dictation** and set **Single-tap shortcut** to **⌃⌥⇧D** (Control + Option + Shift + D). Keep ChatGPT running and choose **Dictation Scope → In all apps** in F5 Dictation. For shortcut status and setup help, choose **Settings… → Set Up Global Dictation…** from the F5 menu. Global dictation requires the ChatGPT desktop app with the single-tap setting. The current desktop app requires macOS 14 or later. [ChatGPT desktop requirements](https://help.openai.com/en/articles/9275200-downloading-the-chatgpt-macos-app)

**See words while you speak.** In Chrome, open the ChatGPT website’s **Settings → Voice** and enable **Always show live transcription**. This setting persists across recordings. ChatGPT desktop has its own switch under **Settings → Voice → Dictation**. A new Codex conversation can still show only the waveform while recording. In other apps, the global recorder inserts the text on the second tap.

**Hide or restore the menu bar icon.** In **Settings…**, clear **Show icon in the menu bar**. The shortcut keeps working. To bring the icon back, reopen **F5 听写** from Applications or Spotlight and select the checkbox.

## Permissions and privacy

F5 Dictation uses macOS Accessibility to recognize the active conversation and trigger its dictation controls. ChatGPT or Codex handles the microphone, transcription, and text insertion under its own settings. The utility does not log keystrokes, read the clipboard, record audio, or make network requests. It uses the dictation already available to you, with no separate API key. [Shortcut handling](Hotkey.swift) · [Global dictation](GlobalRelay.swift) · [OpenAI’s dictation FAQ](https://help.openai.com/en/articles/12168547-voice-dictation-faq)

## Background resource use

We measured the main process of version 1.0 in its default scope and compared it with the general-purpose automation tool previously used for the same shortcut.

| Metric | Previous tool | F5 Dictation 1.0 | Reduction |
| --- | ---: | ---: | ---: |
| Average CPU (100% = one core) | 0.33% | 0.07% | 0.26 percentage points |
| Median resident memory (RSS) | 104.0 MiB | 56.3 MiB | 47.7 MiB (about 46%) |

Both runs used the same Mac. We took seven samples with `ps` at five-second intervals and calculated CPU usage from the change in process CPU time over the elapsed time.

## Troubleshooting and maintenance

- **F5 still starts macOS Dictation.** Check that **F5 听写** has Accessibility permission and that the key sends the microphone action. A standard F5 function-key event keeps its normal behavior.
- **The global shortcut is waiting.** Use **Settings… → Set Up Global Dictation…** to check its status. If the shortcut is saved but inactive, finish any current work, quit ChatGPT with **⌘Q**, and reopen it.
- **Launch at login or uninstall.** Run `open -g -W -n -a '/Applications/F5 听写.app' --args --enable-login` to enable launch at login. To uninstall, run the same command with `--disable-login`, quit F5 Dictation, then move the app to the Trash and remove its Accessibility entry.

## Build and contribute

With Xcode Command Line Tools installed, run these commands from the repository root.

```sh
./build.sh        # Build a locally signed app in build/ (ad hoc by default)
./Tests/run.sh    # Test key routing, scope selection, and menu preferences
```

To package an official universal DMG, the maintainer runs `./package-dmg.sh`. The script selects the release certificate by its pinned public fingerprint. The matching private key stays in the maintainer's Keychain and must never be committed.

Contributions for Claude, Gemini, DeepSeek, Claude Code, Google Antigravity, and dsh are welcome. In an issue, name the app and describe how you start and stop its native dictation. For a pull request, include a short test for two taps in the target window and for switching to another window. Safari testing and reports for keyboards with a microphone key are also welcome. [Open an issue](https://github.com/heranliu/f5-dictation/issues)

[MIT license](LICENSE)
