import SwiftUI

@main
struct VoiceKeysMacApp: App {
    @StateObject private var recorder = VoiceRecorder()

    var body: some Scene {
        MenuBarExtra {
            MenuBarView()
                .environmentObject(recorder)
        } label: {
            Image(systemName: recorder.isRecording ? "mic.fill" : "mic")
        }
        // No main window — menu bar only
    }
}
