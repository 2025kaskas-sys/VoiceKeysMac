# VoiceKeysMac - macOS 语音输入工具

macOS 菜单栏语音输入工具，按快捷键说中文 → 自动润色/翻译 → 粘贴到光标位置。

## 功能

- **一键录音**：右 Command 键短按开始/停止
- **浮动计时器**：屏幕顶部显示录音状态和时间
- **中文润色**：去掉口头禅、重复内容，加标点，修错别字
- **英语翻译**：说中文 → 输出地道英语
- **西班牙语翻译**：说中文 → 输出地道西班牙语
- **自动粘贴**：润色/翻译完成后自动粘贴到当前光标位置
- **隐私优先**：语音识别由 Apple 本地处理，录音不保存

## 技术架构

```
右 Command 短按 → AVCaptureSession 录音（同 TypeNo 方案）
  → 录音到 m4a 文件
  → SFSpeechURLRecognitionRequest 语音识别
  → Moonshot API 润色/翻译
  → 自动粘贴（CGEvent 模拟 Cmd+V）
```

录音使用 `AVCaptureSession` + `AVCaptureAudioFileOutput`（参考 [TypeNo](https://github.com/marswaveai/TypeNo) 的实现），是 macOS 上最稳定的录音方式。

## 安装

### 前置条件
- Xcode 16+
- macOS 14+
- [xcodegen](https://github.com/yonaskolb/XcodeGen)（`brew install xcodegen`）

### 步骤

1. Clone 仓库
```bash
git clone https://github.com/2025kaskas-sys/VoiceKeysMac.git
cd VoiceKeysMac
```

2. 生成 Xcode 项目
```bash
xcodegen generate
```

3. 打开并运行
```bash
open VoiceKeysMac.xcodeproj
# Cmd+R 运行
```

4. 授权权限（首次运行会弹窗）
- **麦克风**：系统设置 → 隐私与安全 → 麦克风 → 允许 VoiceKeysMac
- **辅助功能**：系统设置 → 隐私与安全 → 辅助功能 → 允许 VoiceKeysMac
- **语音识别**：系统设置 → 隐私与安全 → 语音识别 → 允许 VoiceKeysMac

## 使用方法

1. 运行后菜单栏出现麦克风图标 🎤
2. **短按右 Command 键**（<0.3秒）→ 开始录音 → 屏幕顶部出现「🔴 录音中 0:00」
3. 说话（中文）
4. **再次短按右 Command 键** → 停止 → 「✨ 润色中...」→ 文字自动粘贴
5. 点菜单栏图标可切换输出语言

**注意**：正常使用 Cmd+C、Cmd+V 等快捷键不会误触发（需要按住 >0.3秒或配合其他键）。

## API 配置

默认使用 Moonshot API（`moonshot-v1-8k` 模型）。如需更换：

编辑 `Services/VoiceRecorder.swift`：
```swift
private let apiKey = "你的API Key"
```

润色/翻译 API 兼容所有 OpenAI 格式接口，修改 `polish()` 方法中的 URL 和模型名即可。

## 项目结构

```
VoiceKeysMac/
├── App/
│   ├── VoiceKeysMacApp.swift    # 入口，菜单栏 App
│   └── MenuBarView.swift        # 菜单栏下拉界面
├── Services/
│   └── VoiceRecorder.swift      # 核心：录音+识别+润色+粘贴+快捷键
├── Resources/                   # 图标
└── project.yml                  # xcodegen 配置
```

## 快捷键修改

默认使用右 Command 键。如需更改，编辑 `Services/VoiceRecorder.swift`：

```swift
private let hotkeyKeyCode: UInt16 = 54  // 右 Command
private let hotkeyFlag: NSEvent.ModifierFlags = .command
```

可选值：
| 键 | keyCode | flag |
|---|---|---|
| 左 Control | 59 | .control |
| 右 Control | 62 | .control |
| 左 Option | 58 | .option |
| 右 Option | 61 | .option |
| 左 Command | 55 | .command |
| 右 Command | 54 | .command |
| 左 Shift | 56 | .shift |
| 右 Shift | 60 | .shift |

## 致谢

- [TypeNo](https://github.com/marswaveai/TypeNo) — 录音方案和快捷键检测方式参考
- [Moonshot AI](https://platform.moonshot.ai) — 文字润色和翻译 API

## License

MIT
