<img src="Resources/AppIcon.png" width="80" height="80" alt="">

# F5 听写

[English](README.md) · 简体中文

用 Mac 键盘上的麦克风键调用 ChatGPT 或 Codex 自带的听写。**按一下开始说话，再按一下结束，文字留在输入框里，改好就能发。**

用语音写提示词时，我们经常需要纠正 macOS 听错的词，ChatGPT 的转写更接近原话。于是我们做了这个菜单栏小工具，让习惯按的那颗键直接启动 ChatGPT 听写。你也可以用它在备忘录、邮件和其他应用里写字。

**[下载 Mac 版 F5 听写 1.2.4（DMG）](https://github.com/heranliu/f5-dictation/releases/download/v1.2.4/F5-Dictation-1.2.4.dmg)** · [版本说明](https://github.com/heranliu/f5-dictation/releases/tag/v1.2.4)

macOS 13 或更新版本 · 支持 Apple 芯片和 Intel · 需要带麦克风键的苹果键盘

## 安装

1. 打开 DMG，将 **F5 听写** 拖到旁边的 **Applications（应用程序）** 文件夹。
2. 从「应用程序」打开 **F5 听写**。点菜单栏的麦克风声波图标，选择「启用辅助功能…」，在「系统设置 → 隐私与安全性 → 辅助功能」中打开 **F5 听写** 的开关。
3. 在 Chrome 的 `chatgpt.com` 网页或 Mac 的 Codex 对话里点一下输入框，按键盘上的麦克风键（通常是 **F5**）开始说话，再按一下结束。

**首次打开。** 1.2.4 使用本地临时签名，未使用 Apple Developer ID 签名，也未经过 Apple 公证。如果 macOS 提示无法验证开发者，确认安装包来自本项目且你信任该版本后，可在尝试打开应用后，到「系统设置 → 隐私与安全性」为这个应用选择「仍要打开」。[Apple 官方说明](https://support.apple.com/zh-cn/102445)

## 选择听写范围

打开 F5 菜单中的「听写范围」。勾选项就是当前保存的模式。

| 按下麦克风键的位置 | 仅在 ChatGPT 网页和 Codex 中（默认） | 在所有应用中 |
| --- | --- | --- |
| Chrome 或 Safari 中的 ChatGPT 对话 | 在对话输入框中听写 | 在对话输入框中听写 |
| 桌面端能识别的 Codex 界面 | 启动或结束 Codex 听写 | 使用当前对话的听写 |
| 桌面端能识别的 ChatGPT 或 Work 对话 | 保留 macOS 原有按键行为 | 使用当前对话的听写 |
| 其他应用或网站的输入框 | 保留 macOS 原有按键行为 | 调用 ChatGPT 桌面版听写并插入定稿 |

**设置全局听写。** 在 ChatGPT 桌面版的「设置 → 语音 → 听写」中，将「单击快捷键」设为 **⌃⌥⇧D**（Control + Option + Shift + D）。保持 ChatGPT 运行，再到 F5 菜单的「听写范围」中选择「在所有应用中」。要查看快捷键状态或配置说明，打开 F5 菜单的「设置… → 设置全局听写…」。全局听写需要提供「单击快捷键」的 ChatGPT 桌面版，当前桌面版要求 macOS 14 或更新版本。[ChatGPT 桌面版系统要求](https://help.openai.com/en/articles/9275200-downloading-the-chatgpt-macos-app)

**边说边看文字。** 在 Chrome 里打开 ChatGPT 网页的「设置 → 语音」，开启「始终显示实时转写文本」。以后的录音会记住这个选择。桌面版有单独的开关，位于「设置 → 语音 → 听写」。Codex 新对话录音时仍可能只显示波形。在其他应用里，全局听写会在第二次按键后插入文字。

**隐藏或恢复菜单栏图标。** 在「设置…」中取消勾选「在菜单栏显示图标」，F5 会继续在后台工作。从「应用程序」或聚焦搜索（Spotlight）重新打开 **F5 听写**，勾选该选项即可恢复图标。

## 权限与隐私

F5 听写使用 macOS 的辅助功能权限来识别当前对话，并触发相应的听写控件。录音、转写和文字插入由 ChatGPT 或 Codex 按各自的设置处理。F5 听写本身不记录按键、不读取剪贴板、不录音，也不发起网络请求。使用已有的听写功能即可，无需单独的 API 密钥。[按键处理源码](Hotkey.swift) · [全局听写源码](GlobalRelay.swift) · [OpenAI 听写说明](https://help.openai.com/en/articles/12168547-voice-dictation-faq)

## 后台资源占用

我们在默认听写范围下测量了 1.0 版的主进程，并与此前用来实现同一快捷键的通用自动化工具进行了比较。

| 指标 | 旧工具 | F5 听写 1.0 | 本次降幅 |
| --- | ---: | ---: | ---: |
| 平均 CPU 占用（单核为 100%） | 0.33% | 0.07% | 0.26 个百分点 |
| 常驻内存中位数（RSS） | 104.0 MiB | 56.3 MiB | 47.7 MiB（约 46%） |

两次测量使用同一台 Mac，每隔 5 秒用 `ps` 采样一次，各取 7 个读数。平均 CPU 占用按采样期间进程消耗的 CPU 时间除以经过的时间计算。

## 常见问题与维护

- **按 F5 仍会启动 macOS 听写。** 检查 **F5 听写** 的辅助功能授权，并确认按下的是带麦克风符号的键。标准 F5 功能键保留原有行为。升级后如果切换授权开关仍无效，可移除旧条目，再从「应用程序」添加新版。
- **菜单显示正在等待全局快捷键。** 从「设置… → 设置全局听写…」查看状态。如果快捷键已保存但监听尚未启动，先完成当前任务，再按 **⌘Q** 退出并重新打开 ChatGPT。
- **更新。** 从菜单退出 F5 听写，用新版本替换「应用程序」中的旧版，再重新打开。macOS 可能需要为新版重新授予辅助功能权限。
- **登录启动与卸载。** 运行 `open -g -W -n -a '/Applications/F5 听写.app' --args --enable-login` 可开启登录启动。卸载前将命令中的参数改为 `--disable-login` 并运行，再退出 F5 听写，把应用移到废纸篓，并移除它的辅助功能权限。

## 编译与贡献

安装 Xcode Command Line Tools 后，在项目根目录运行相应命令。

```sh
./build.sh        # 在 build/ 中生成应用
./Tests/run.sh    # 测试按键路由、范围切换和菜单设置
./package-dmg.sh  # 在 build/ 中生成可拖拽安装的通用版 DMG
```

欢迎开发者适配 Claude、Gemini、DeepSeek 的对话界面，以及 Claude Code、Google Antigravity、dsh 等开发工具。提出适配需求时，请写明具体应用，以及平时如何启动和结束它自带的听写。提交 Pull Request 时，请附上在目标窗口按两次键、以及切换窗口后的测试步骤。也欢迎反馈 Safari 和其他带麦克风键的键盘上的实测结果。[提交 Issue](https://github.com/heranliu/f5-dictation/issues)

[MIT 许可证](LICENSE)
