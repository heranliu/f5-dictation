# F5 Dictation

English · [简体中文](README.zh-CN.md)

When dictating prompts on the Mac, we often had to go back and fix words that macOS Dictation misheard. ChatGPT’s own dictation needed fewer corrections, and we wanted to use it with the same microphone key we already used on the Mac.

In a Codex conversation or on the ChatGPT website, tap the microphone key to start the app’s own dictation. Tap it again to finish. The text appears in the message box for you to review and send. Elsewhere, the key keeps its usual macOS behavior.

## Where it works

| Where you press the key | What F5 Dictation does |
| --- | --- |
| A recognized Codex view in the ChatGPT desktop app | Sends the built-in dictation shortcut, Command + Shift + D. |
| A focused page on `https://chatgpt.com` in Google Chrome or Safari | Sends Control + Shift + D to the browser. |
| Another app, another site, or the browser address bar | Passes the original key event through. |

Use the physical key with the microphone symbol, usually in the F5 position. The utility recognizes the macOS microphone key event (key code 176). A standard F5 event keeps its normal function. Holding the key triggers the shortcut once.

## Background resource use

| Metric | Previous setup (general-purpose automation tool) | F5 Dictation | Decrease in this run |
| --- | ---: | ---: | ---: |
| Average CPU (100% = one core) | 0.33% | 0.07% | 0.26 percentage points |
| Median resident memory (RSS) | 104.0 MiB | 56.3 MiB | 47.7 MiB (about 46%) |

We enabled the same F5 shortcut in each setup and sampled each tool’s main process separately on the same Mac. We took seven readings with `ps` at five-second intervals over about 30 seconds. CPU usage is the change in process CPU time divided by elapsed time. These figures describe the background cost of the shortcut on this Mac.

## Build and run

You need macOS 13 or later, Xcode Command Line Tools, and an Apple keyboard that produces the microphone key event. Dictation must be available in the target app or website.

1. Download and extract the source from GitHub, or clone the repository. Run the build script from the project directory.

   ```sh
   ./build.sh
   ```

2. Move `build/F5 听写.app` into **Applications**. The build script signs the app locally. Leave the app in its final location before granting permission.
3. Run the first-time setup command. In **System Settings → Privacy & Security → Accessibility**, enable **F5 听写**. The command waits for permission and then exits.

   ```sh
   open -g -W -n -a '/Applications/F5 听写.app' --args --prepare
   ```

4. Start the background app, focus the message box, and tap the microphone key.

   ```sh
   open -g -a '/Applications/F5 听写.app'
   ```

To start it at login, run `open -g -W -n -a '/Applications/F5 听写.app' --args --enable-login`. To uninstall, use the same command with `--disable-login`, quit **F5Dictation** in Activity Monitor, then move the app to the Trash and remove its Accessibility permission.

## Permissions and audio

F5 Dictation uses Accessibility to receive system keyboard events, identify the focused window or website, and send the shortcut. It checks the foreground interface when the microphone key is pressed. The utility does not record keystrokes, access the clipboard, open the microphone, or make network requests. ChatGPT or Codex handles recording and transcription under its own settings. [Keyboard event handling](Hotkey.swift) · [Window and website checks](Scope.swift) · [OpenAI dictation FAQ](https://help.openai.com/en/articles/12168547-voice-dictation-faq)

## Compatibility

Foreground detection has been verified in Codex and Chrome. The URL and key-event checks have also been tested. Safari detection and the full physical-key recording cycle still need hands-on verification. The desktop mode check recognizes English and Chinese interface labels. If a tap has no effect, try the shortcut in the table directly. An app update or a custom binding can change it.

## Contributing

Would you like to use the microphone key with Claude, Gemini, or DeepSeek, or in a developer tool such as Claude Code, Google Antigravity, or dsh? Open an issue with the app or website you use and describe how you start and finish voice input there. Pull requests are welcome too. A useful test is to try both taps in the new client, then switch to another app or tab and check that the key still has its usual behavior.

## License

[MIT](LICENSE)
