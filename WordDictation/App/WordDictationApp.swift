import SwiftUI

@main
struct WordDictationApp: App {
    // 全局单例：词库、历史、语音
    @StateObject private var libraryStore = WordLibraryStore.shared
    @StateObject private var historyStore = HistoryStore.shared
    @StateObject private var speech = SpeechService.shared
    @StateObject private var settings = SettingsStore.shared
    @StateObject private var trainingProgress = TrainingProgressStore.shared

    init() {
        // 首次启动时让库加载就绪（reload 已在 init 内调用）
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(libraryStore)
                .environmentObject(historyStore)
                .environmentObject(speech)
                .environmentObject(settings)
                .environmentObject(trainingProgress)
        }
    }
}
