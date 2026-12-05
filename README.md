# F5 Dictation

English · [简体中文](README.zh-CN.md)

When dictating prompts on the Mac, we often had to go back and fix words that macOS Dictation misheard. ChatGPT’s own dictation needed fewer corrections, and we wanted to use it with the same microphone key we already used on the Mac.

Tap the microphone key to start dictating and tap it again to finish. By default, this works in Codex and on the ChatGPT website, where the text appears in the message box for review. Choose **In all apps** in the menu bar to dictate into text fields in Notes, Mail, and other apps using ChatGPT desktop.

## Choose where F5 works

Click the microphone and waveform icon in the Mac menu bar to choose a mode. The app remembers your selection.

- **Only in ChatGPT Web and Codex** (default). The table below shows how the key works in each context.
- **In all apps**. F5 uses the conversation’s microphone on recognized ChatGPT webpages and in recognized ChatGPT and Codex conversations in the desktop app. In other apps, place the cursor in a text field. The first tap starts ChatGPT’s global dictation and the second inserts the finished transcript.

Choosing **In all apps** saves your preference immediately. If the menu shows **Waiting for ChatGPT’s global shortcut**, choose **Set Up Global Dictation…** to see its status. For first-time setup, open **Settings → Voice → Dictation** in ChatGPT and set **Single-tap shortcut** to **Control + Option + Shift + D (⌃⌥⇧D)**. Keep ChatGPT desktop running. On first use, it may ask for Microphone, Input Monitoring, and Accessibility permissions. Secure fields such as password boxes may restrict dictation.

If the ChatGPT setup window shows “Something went wrong…”, finish any active work, quit ChatGPT with ⌘Q, and reopen it. This reloads the setup window and saved shortcuts. Open the F5 menu again to check whether the shortcut listener is ready. With a text field focused, the app’s `--route` diagnostic reports which dictation control or shortcut F5 would use.

### Default mode behavior

| Where you press the key | What F5 Dictation does |
| --- | --- |
| A recognized Codex view in the ChatGPT desktop app | Sends the built-in dictation shortcut, Command + Shift + D. |
| A focused page on `https://chatgpt.com` in Google Chrome or Safari | Sends Control + Shift + D to the browser. |
| Another app, another site, or the browser address bar | Passes the original key event through. |

Use the physical key with the microphone symbol, usually in the F5 position. The utility recognizes the macOS microphone key event (key code 176). A standard F5 event keeps its normal function. Holding the key triggers the shortcut once.

## Hide or restore the menu bar icon

Choose **Settings…** from the F5 menu and clear **Show icon in the menu bar**. F5 continues to work in the background. To return to Settings, open **F5 听写** from Applications in Finder or search for it with Spotlight. Look for the white microphone on a teal keycap. You can change the dictation scope there or select the checkbox to restore the icon.

## See words while you speak

In **In all apps** mode, F5 looks for the **Dictate** button in the ChatGPT desktop composer, including Work and Codex conversations. Tap F5 again to finish and leave the text in the composer for review. In conversations that support Live Dictation, click the waveform to show or hide the words while recording. To open the preview automatically on desktop, turn on **Settings → Voice → Dictation → Always show live transcription**. [ChatGPT release notes](https://help.openai.com/en/articles/6825453-chatgpt-release-notes)

On the ChatGPT website in Chrome, focus the conversation’s message box to use its own dictation and view text as you speak when available. In forms on other websites and in apps such as Notes, ChatGPT’s global dictation shows a floating waveform and inserts the finished text after the second tap. Both paths use ChatGPT’s included dictation and require no separate API key.

## Background resource use

| Metric | Previous setup (general-purpose automation tool) | F5 Dictation | Decrease in this run |
| --- | ---: | ---: | ---: |
| Average CPU (100% = one core) | 0.33% | 0.07% | 0.26 percentage points |
| Median resident memory (RSS) | 104.0 MiB | 56.3 MiB | 47.7 MiB (about 46%) |

These measurements cover version 1.0, which supported the default mode only. We enabled the same F5 shortcut in each setup and sampled each tool’s main process separately on the same Mac. We took seven readings with `ps` at five-second intervals over about 30 seconds. CPU usage is the change in process CPU time divided by elapsed time.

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

After replacing an installed build, run `open -g -n -a '/Applications/F5 听写.app' --args --upgrade`. If the F5 menu or Settings window offers **Enable Accessibility…**, use it to authorize the updated build in System Settings. If macOS still lists the previous build, remove its entry with **−**, add the installed app from **Applications** with **+**, and enable it. The updated app takes over once it can receive key events.

## Permissions and audio

F5 Dictation uses Accessibility to handle the microphone key and send shortcuts. F5 checks the foreground interface on a key press. When the target changes between taps, F5 can ask macOS whether the previous app is using audio input. This check returns an activity flag and reads no audio samples. When F5 starts dictation in a desktop conversation, it reads ChatGPT’s saved live transcription preference. If enabled, F5 tries to open the preview for that recording. To start global dictation, F5 also checks ChatGPT’s shortcut configuration and its running shortcut listener. The utility does not record keystrokes, access the clipboard, open the microphone, or make network requests. ChatGPT or Codex handles recording, transcription, and insertion under its own settings. [Keyboard event handling](Hotkey.swift) · [Global dictation handling](GlobalRelay.swift) · [OpenAI dictation FAQ](https://help.openai.com/en/articles/12168547-voice-dictation-faq)

## Compatibility

Foreground detection has been verified in Codex and Chrome, along with menu selection and key routing in both modes. Run `./Tests/run.sh` to check two-tap behavior, key repeat, scope changes, and shortcut matching. Safari detection and the full physical-key recording and insertion cycle still need hands-on verification. The default mode recognizes English and Chinese desktop interface labels. Global mode requires a ChatGPT desktop build with the Single-tap shortcut setting. If F5 stops working after an update, try the configured shortcut directly in a text field.

## Contributing

Would you like to use the microphone key with Claude, Gemini, or DeepSeek, or in a developer tool such as Claude Code, Google Antigravity, or dsh? Open an issue with the app or website you use and describe how you start and finish voice input there. Pull requests are welcome too. A useful test is to try both taps in the new client, then switch to another app or tab and check that the key still has its usual behavior.

## License

[MIT](LICENSE)
