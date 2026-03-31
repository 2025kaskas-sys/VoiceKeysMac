import Foundation
import AVFoundation
import Speech
import AppKit

@MainActor
final class VoiceRecorder: NSObject, ObservableObject, AVCaptureFileOutputRecordingDelegate {
    enum State: Equatable {
        case idle
        case recording
        case processing
        case done
        case error(String)
    }

    @Published var state: State = .idle
    @Published var isRecording = false
    @Published var liveTranscript = ""
    @Published var lastResult = ""
    @Published var outputLocale = "zh-Hans"
    @Published var recordingDuration: TimeInterval = 0

    // AVCaptureSession based recording (same approach as TypeNo)
    private var captureSession: AVCaptureSession?
    private var fileOutput: AVCaptureAudioFileOutput?
    private var recordingURL: URL?
    private var stopContinuation: CheckedContinuation<URL, Error>?
    private var recordingTimer: Timer?
    private var recordingStartTime: Date?
    private var floatingPanel: NSPanel?

    // Hotkey detection (same approach as TypeNo)
    private var flagsMonitor: Any?
    private var keyMonitor: Any?
    private var localFlagsMonitor: Any?
    private var localKeyMonitor: Any?
    private var keyDownAt: Date?
    private var otherKeyPressed = false
    private let hotkeyKeyCode: UInt16 = 54  // Right Command
    private let hotkeyFlag: NSEvent.ModifierFlags = .command

    private let apiKey = "sk-9N66iM4UbmgZbJQzpoD7HtfPclAuKXhf1OhWCp6wUyNBHoYH"

    override init() {
        super.init()
        requestPermissions()
        startHotkeyMonitor()
    }

    // MARK: - Permissions

    private func requestPermissions() {
        SFSpeechRecognizer.requestAuthorization { _ in }
        AVCaptureDevice.requestAccess(for: .audio) { _ in }
    }

    // MARK: - Hotkey Monitor (same approach as TypeNo)

    private func startHotkeyMonitor() {
        // Track other key presses while modifier is held
        keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] _ in
            self?.otherKeyPressed = true
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            self?.otherKeyPressed = true
            return event
        }

        // Track modifier key press/release
        flagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            Task { @MainActor in self?.handleFlags(event: event) }
        }
        localFlagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            Task { @MainActor in self?.handleFlags(event: event) }
            return event
        }
    }

    private func handleFlags(event: NSEvent) {
        // Check no other modifiers held
        var others: NSEvent.ModifierFlags = [.shift, .option, .command, .control]
        others.remove(hotkeyFlag)
        let hasOtherModifier = !event.modifierFlags.intersection(others).isEmpty

        if event.keyCode == hotkeyKeyCode {
            if keyDownAt == nil {
                // Key pressed down
                if event.modifierFlags.contains(hotkeyFlag) && !hasOtherModifier {
                    keyDownAt = Date()
                    otherKeyPressed = false
                }
            } else if let downAt = keyDownAt {
                // Key released
                let elapsed = Date().timeIntervalSince(downAt)
                let isQuickRelease = elapsed < 0.3 && !otherKeyPressed && !hasOtherModifier
                keyDownAt = nil
                if isQuickRelease {
                    toggleRecording()
                }
            }
        }
    }

    // MARK: - Recording (AVCaptureSession, same as TypeNo)

    func toggleRecording() {
        if isRecording {
            stopAndProcess()
        } else {
            startRecording()
        }
    }

    func startRecording() {
        guard !isRecording else { return }

        // Play sound BEFORE starting capture (so it doesn't get swallowed)
        let sound = NSSound(contentsOfFile: "/System/Library/Sounds/Tink.aiff", byReference: true)
        sound?.play()

        // Brief delay to let the sound finish before mic opens
        usleep(150_000) // 150ms

        // Find microphone
        guard let mic = AVCaptureDevice.default(for: .audio) else {
            showError("找不到麦克风")
            return
        }

        do {
            // Setup capture session
            let session = AVCaptureSession()
            session.beginConfiguration()

            let input = try AVCaptureDeviceInput(device: mic)
            guard session.canAddInput(input) else {
                showError("无法使用麦克风: \(mic.localizedName)")
                return
            }
            session.addInput(input)

            let output = AVCaptureAudioFileOutput()
            guard session.canAddOutput(output) else {
                showError("无法配置音频输出")
                return
            }
            session.addOutput(output)

            session.commitConfiguration()

            // Recording file
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("VoiceKeys", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let url = dir.appendingPathComponent(UUID().uuidString).appendingPathExtension("m4a")

            self.captureSession = session
            self.fileOutput = output
            self.recordingURL = url

            // Start
            session.startRunning()
            output.startRecording(to: url, outputFileType: .m4a, recordingDelegate: self)

            self.isRecording = true
            self.state = .recording
            self.liveTranscript = ""
            self.recordingStartTime = Date()
            self.recordingDuration = 0

            showFloatingPanel()

            recordingTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self = self, let start = self.recordingStartTime else { return }
                    self.recordingDuration = Date().timeIntervalSince(start)
                    self.updateFloatingPanel()
                }
            }

        } catch {
            showError("录音启动失败: \(error.localizedDescription)")
        }
    }

    func stopAndProcess() {
        guard isRecording, let output = fileOutput, output.isRecording else { return }

        NSSound(contentsOfFile: "/System/Library/Sounds/Pop.aiff", byReference: true)?.play()

        isRecording = false
        recordingTimer?.invalidate()
        recordingTimer = nil
        state = .processing
        updateFloatingPanel()

        // Small delay before stopping to capture the last audio buffer
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            output.stopRecording()
            // Recording delegate will be called → fileOutput(_:didFinishRecordingTo:...)
        }
    }

    // MARK: - AVCaptureFileOutputRecordingDelegate

    nonisolated func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        Task { @MainActor in
            // Stop session
            captureSession?.stopRunning()
            captureSession = nil
            fileOutput = nil

            if let error = error {
                showError("录音失败: \(error.localizedDescription)")
                return
            }

            // Transcribe and polish
            transcribeAndPolish(fileURL: outputFileURL)
        }
    }

    // MARK: - Transcription

    private func transcribeAndPolish(fileURL: URL) {
        // Check file exists and has content
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            showError("录音文件不存在")
            return
        }
        let fileSize = (try? FileManager.default.attributesOfItem(atPath: fileURL.path)[.size] as? Int) ?? 0
        guard fileSize > 100 else {
            showError("录音文件为空 (\(fileSize) bytes)")
            return
        }

        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-Hans")),
              recognizer.isAvailable else {
            showError("语音识别不可用")
            return
        }

        // Update panel to show transcribing status
        state = .processing
        updateFloatingPanel()

        let request = SFSpeechURLRecognitionRequest(url: fileURL)
        request.addsPunctuation = true

        var bestText = ""

        recognizer.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor in
                guard let self = self else { return }

                if let result = result {
                    bestText = result.bestTranscription.formattedString
                    self.liveTranscript = bestText

                    if result.isFinal {
                        guard !bestText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                            self.showError("没有检测到语音")
                            return
                        }

                        await self.polishAndPaste(rawText: bestText)
                        try? FileManager.default.removeItem(at: fileURL)
                    }
                }

                if let error = error {
                    // If we have partial text, use it anyway
                    if !bestText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        await self.polishAndPaste(rawText: bestText)
                        try? FileManager.default.removeItem(at: fileURL)
                    } else {
                        self.showError("识别失败: \(error.localizedDescription)")
                    }
                }
            }
        }
    }

    private func polishAndPaste(rawText: String) async {
        let locale = outputLocale
        let langName = languageName(for: locale)
        var finalText = rawText

        if !apiKey.isEmpty {
            do {
                finalText = try await polish(text: rawText, outputLanguage: langName, outputLocale: locale)
            } catch { }
        }

        lastResult = finalText

        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(finalText, forType: .string)
        simulatePaste()

        NSSound(contentsOfFile: "/System/Library/Sounds/Glass.aiff", byReference: true)?.play()

        state = .done
        hideFloatingPanel()

        try? await Task.sleep(nanoseconds: 2_000_000_000)
        state = .idle
    }

    // MARK: - Error

    private func showError(_ msg: String) {
        state = .error(msg)
        isRecording = false
        recordingTimer?.invalidate()
        captureSession?.stopRunning()
        captureSession = nil
        fileOutput = nil

        if floatingPanel == nil { showFloatingPanel() }

        if let panel = floatingPanel {
            let label = NSTextField(labelWithString: "❌ \(msg)")
            label.font = NSFont.systemFont(ofSize: 13, weight: .medium)
            label.textColor = .systemRed
            label.alignment = .center
            label.lineBreakMode = .byWordWrapping
            label.maximumNumberOfLines = 2
            label.frame = NSRect(x: 10, y: 10, width: 280, height: 40)
            panel.setContentSize(NSSize(width: 300, height: 60))
            panel.contentView?.subviews.forEach { $0.removeFromSuperview() }
            panel.contentView?.addSubview(label)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            self?.hideFloatingPanel()
            self?.state = .idle
        }
    }

    // MARK: - Floating Panel

    private func showFloatingPanel() {
        hideFloatingPanel()

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 240, height: 60),
            styleMask: [.nonactivatingPanel, .hudWindow],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = NSColor.black.withAlphaComponent(0.85)
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        if let screen = NSScreen.main {
            let x = (screen.frame.width - 240) / 2
            let y = screen.frame.height - 100
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        }

        updatePanelContent(panel)
        panel.orderFront(nil)
        floatingPanel = panel
    }

    private func updateFloatingPanel() {
        guard let panel = floatingPanel else { return }
        updatePanelContent(panel)
    }

    private func updatePanelContent(_ panel: NSPanel) {
        let seconds = Int(recordingDuration)
        let timeStr = String(format: "%d:%02d", seconds / 60, seconds % 60)

        let statusText: String
        switch state {
        case .recording: statusText = "🔴 录音中  \(timeStr)"
        case .processing: statusText = "✨ 润色中..."
        default: statusText = ""
        }

        let label = NSTextField(labelWithString: statusText)
        label.font = NSFont.systemFont(ofSize: 16, weight: .medium)
        label.textColor = .white
        label.alignment = .center
        label.frame = NSRect(x: 0, y: 15, width: 240, height: 30)

        panel.contentView?.subviews.forEach { $0.removeFromSuperview() }
        panel.contentView?.addSubview(label)
    }

    private func hideFloatingPanel() {
        floatingPanel?.close()
        floatingPanel = nil
    }

    // MARK: - Paste

    private func simulatePaste() {
        let src = CGEventSource(stateID: .hidSystemState)
        let keyDown = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(9), keyDown: true)
        keyDown?.flags = .maskCommand
        let keyUp = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(9), keyDown: false)
        keyUp?.flags = .maskCommand
        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
    }

    // MARK: - Polishing API

    private func polish(text: String, outputLanguage: String, outputLocale: String) async throws -> String {
        let systemPrompt: String
        if outputLocale == "zh-Hans" {
            systemPrompt = """
            你的任务是把语音转文字的原始中文输出整理成自然、清晰的文字。
            原始文字来自语音识别，可能有：重复啰嗦、口语化表达、没有标点、错别字。
            你必须：
            1. 去掉明显的重复和口头禅（嗯、就是说、你知道吧），但保留说话人的语气和风格
            2. 整理成通顺的句子，加标点符号，修正错别字
            3. 适度精简，但不要过度压缩——保持自然、像人说的话
            4. 保持原意和说话人的个性
            只输出整理后的文字，不要回答问题，不要解释，不要加引号。
            """
        } else {
            systemPrompt = """
            你的任务是把用户的中文语音识别文字翻译成\(outputLanguage)。
            原始文字是中文语音识别输出，可能有重复、口头禅、错别字。
            你必须：
            1. 先理解中文原意（忽略重复和口头禅）
            2. 翻译成自然、地道的\(outputLanguage)
            3. 不要逐字翻译，要意译，让母语者读起来自然
            4. 加正确的标点符号
            只输出翻译后的\(outputLanguage)文字，不要保留中文，不要解释，不要加引号。
            """
        }

        let body: [String: Any] = [
            "model": "moonshot-v1-8k",
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": text]
            ],
            "max_tokens": 1024
        ]

        var request = URLRequest(url: URL(string: "https://api.moonshot.ai/v1/chat/completions")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.timeoutInterval = 20

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else { return text }

        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        if let choices = json?["choices"] as? [[String: Any]],
           let message = choices.first?["message"] as? [String: Any],
           let content = message["content"] as? String {
            let polished = content.trimmingCharacters(in: .whitespacesAndNewlines)
            return polished.isEmpty ? text : polished
        }
        return text
    }

    private func languageName(for locale: String) -> String {
        switch locale {
        case "en-US": return "English"
        case "es-ES": return "Español"
        default: return "中文"
        }
    }
}
