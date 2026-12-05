# F5 听写

[English](README.md) · 简体中文

在 Codex 或 ChatGPT 输入框里，按一下 Mac 键盘上的麦克风键开始听写，再按一下结束。转写的文字会留在输入框里，你可以改好再发送。切换到其他应用或网页后，这颗键继续执行原来的 macOS 功能。

## 在哪里生效

| 按键时所在的位置 | F5 听写的行为 |
| --- | --- |
| ChatGPT 桌面应用中能识别的 Codex 界面 | 发送内置听写快捷键 Command + Shift + D。 |
| Google Chrome 或 Safari 中的 `https://chatgpt.com`，焦点在网页内容里 | 向浏览器发送 Control + Shift + D。 |
| 其他应用、其他网站或浏览器地址栏 | 将原按键交还给系统。 |

请按键盘上印有麦克风图标的实体键，通常在 F5 的位置。程序识别 macOS 的麦克风键事件（键码 176）。标准 F5 键事件保留原来的功能。长按麦克风键只会触发一次快捷键。

## 编译和运行

需要 macOS 13 或更新版本、Xcode Command Line Tools，以及能发出麦克风键事件的苹果键盘。所用的应用或网页需要支持听写。

1. 从 GitHub 下载并解压源码，或克隆仓库。进入项目目录并运行编译脚本。

   ```sh
   ./build.sh
   ```

2. 将 `build/F5 听写.app` 移到「应用程序」。编译脚本会在本机为应用签名，请先放好应用再授权。
3. 运行首次设置命令，在「系统设置 → 隐私与安全性 → 辅助功能」中打开 **F5 听写**。命令会等待授权，完成后退出。

   ```sh
   open -g -W -n -a '/Applications/F5 听写.app' --args --prepare
   ```

4. 启动后台程序，点进输入框，按下麦克风键。

   ```sh
   open -g -a '/Applications/F5 听写.app'
   ```

要设为登录时启动，运行 `open -g -W -n -a '/Applications/F5 听写.app' --args --enable-login`。要卸载，先把这条命令的参数换成 `--disable-login` 并运行，再到「活动监视器」退出 **F5Dictation**，把应用移到废纸篓，并移除它的辅助功能权限。

## 权限与音频

F5 听写通过「辅助功能」权限接收系统键盘事件、识别焦点所在的窗口或网页，并发送快捷键。只有按下麦克风键时才检查前台界面。工具不记录按键、不读剪贴板，也不打开麦克风或发起网络请求。录音和转写由 ChatGPT 或 Codex 按各自的设置处理。[按键处理源码](Hotkey.swift) · [窗口与网址识别源码](Scope.swift) · [OpenAI 听写说明](https://help.openai.com/en/articles/12168547-voice-dictation-faq)

## 兼容性

已验证 Codex 和 Chrome 的前台界面识别，并测试了网址匹配和按键处理。Safari 的界面识别，以及用实体键完成两次按键和录音的完整流程，仍待实测。桌面端的模式识别支持英文和中文界面标签。如果按键没有反应，可以先直接试用表中的快捷键。应用更新或自定义绑定可能会改变它。

## 相关项目

[Handy](https://github.com/cjpais/Handy) 支持跨平台本地语音转写。[VoiceInk](https://github.com/Beingpax/VoiceInk) 是一款支持本机模型的 macOS 听写应用。

## 许可证

[MIT](LICENSE)
