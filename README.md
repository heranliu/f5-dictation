<img src="Resources/AppIcon.png" width="80" height="80" alt="">

# F5 Dictation

English · [简体中文](README.zh-CN.md)

Use the microphone key on your Mac to dictate into ChatGPT or Codex. **Tap once to speak. Tap again to leave the transcript in the text box, ready to edit.**

We built F5 Dictation because ChatGPT needed fewer corrections than macOS Dictation when we spoke our prompts. This small menu bar app gives ChatGPT’s own dictation the key you already reach for. You can also use it to write in Notes, Mail, and other apps.

**[Download F5 Dictation 1.2.4 for Mac (.dmg)](https://github.com/heranliu/f5-dictation/releases/download/v1.2.4/F5-Dictation-1.2.4.dmg)** · [Release notes](https://github.com/heranliu/f5-dictation/releases/tag/v1.2.4)

macOS 13 or later · Apple silicon and Intel · Apple keyboard with a microphone key

## Install

1. Open the DMG and drag **F5 听写** onto **Applications**. The app uses this name in Finder in both languages.
2. Open **F5 听写** from Applications. Click its waveform and microphone icon in the menu bar and choose **Enable Accessibility…**. Turn on **F5 听写** in **System Settings → Privacy & Security → Accessibility**.
3. Open a conversation on `chatgpt.com` in Chrome or in Codex on your Mac. Click the message box and tap the microphone key, usually **F5**. Tap again when you finish speaking.

**First launch on a new Mac.** Version 1.2.4 is ad-hoc signed and has no Apple Developer ID signature or notarization. If macOS blocks the first launch because it cannot verify the developer, and you trust your download from this release, choose **Open Anyway** for this app in **System Settings → Privacy & Security** after the first attempt. [Apple’s first-launch guide](https://support.apple.com/en-us/102445)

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

- **F5 still starts macOS Dictation.** Check that **F5 听写** has Accessibility permission and that the key sends the microphone action. A standard F5 function-key event keeps its normal behavior. After an update, if toggling the permission has no effect, remove the old entry and add the copy in Applications.
- **The global shortcut is waiting.** Use **Settings… → Set Up Global Dictation…** to check its status. If the shortcut is saved but inactive, finish any current work, quit ChatGPT with **⌘Q**, and reopen it.
- **Updates.** Quit F5 Dictation from its menu, replace the copy in Applications with the new release, then open it. macOS may ask for Accessibility permission for the new build.
- **Launch at login or uninstall.** Run `open -g -W -n -a '/Applications/F5 听写.app' --args --enable-login` to enable launch at login. To uninstall, run the same command with `--disable-login`, quit F5 Dictation, then move the app to the Trash and remove its Accessibility entry.

## Build and contribute

With Xcode Command Line Tools installed, run these commands from the repository root.

```sh
./build.sh        # Build the app in build/
./Tests/run.sh    # Test key routing, scope selection, and menu preferences
./package-dmg.sh  # Build the universal drag-to-install DMG in build/
```

Contributions for Claude, Gemini, DeepSeek, Claude Code, Google Antigravity, and dsh are welcome. In an issue, name the app and describe how you start and stop its native dictation. For a pull request, include a short test for two taps in the target window and for switching to another window. Safari testing and reports for keyboards with a microphone key are also welcome. [Open an issue](https://github.com/heranliu/f5-dictation/issues)

[MIT license](LICENSE)
