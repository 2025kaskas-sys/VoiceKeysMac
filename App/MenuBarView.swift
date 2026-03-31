import SwiftUI

struct MenuBarView: View {
    @EnvironmentObject var recorder: VoiceRecorder

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Status
            HStack {
                Circle()
                    .fill(recorder.isRecording ? .red : .green)
                    .frame(width: 8, height: 8)
                Text(statusText)
                    .font(.system(size: 13))
            }

            Divider()

            // Record / Stop
            if recorder.isRecording {
                Button("⏹ 停止录音 (右⌘)") {
                    recorder.stopAndProcess()
                }

                if !recorder.liveTranscript.isEmpty {
                    Text(recorder.liveTranscript)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .lineLimit(3)
                        .frame(maxWidth: 280)
                }
            } else {
                Button("🎤 开始录音 (右⌘)") {
                    recorder.startRecording()
                }
            }

            Divider()

            // Language
            Text("输出语言:")
                .font(.system(size: 11))
                .foregroundColor(.secondary)

            Picker("", selection: $recorder.outputLocale) {
                Text("🇨🇳 中文（润色）").tag("zh-Hans")
                Text("🇺🇸 English（翻译）").tag("en-US")
                Text("🇪🇸 Español（翻译）").tag("es-ES")
            }
            .pickerStyle(.inline)
            .labelsHidden()

            Divider()

            // Last result
            if !recorder.lastResult.isEmpty {
                Text("上次结果:")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                Text(recorder.lastResult)
                    .font(.system(size: 12))
                    .lineLimit(5)
                    .frame(maxWidth: 280)
                    .textSelection(.enabled)

                Button("复制") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(recorder.lastResult, forType: .string)
                }
                .font(.system(size: 11))

                Divider()
            }

            Button("退出 VoiceKeys") {
                NSApplication.shared.terminate(nil)
            }
        }
        .padding(8)
        .frame(width: 300)
    }

    private var statusText: String {
        switch recorder.state {
        case .idle: return "就绪 — 右⌘ 开始/停止"
        case .recording: return "录音中..."
        case .processing: return "润色中..."
        case .done: return "完成 ✓"
        case .error(let msg): return "错误: \(msg)"
        }
    }
}
