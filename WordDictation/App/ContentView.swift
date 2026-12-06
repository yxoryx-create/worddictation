import SwiftUI

/// 根视图：TabView 分三个入口 —— 听写 / 历史 / 设置
struct ContentView: View {

    @EnvironmentObject var libraryStore: WordLibraryStore
    @EnvironmentObject var historyStore: HistoryStore

    var body: some View {
        TabView {
            NavigationStack {
                HomeView()
            }
            .tabItem {
                Label("听写", systemImage: "speaker.wave.2.fill")
            }

            NavigationStack {
                HistoryView()
            }
            .tabItem {
                Label("历史", systemImage: "clock.arrow.circlepath")
            }

            NavigationStack {
                SettingsView()
            }
            .tabItem {
                Label("设置", systemImage: "gearshape.fill")
            }
        }
        .tint(.blue)
    }
}

#Preview {
    ContentView()
    .environmentObject(WordLibraryStore.shared)
    .environmentObject(HistoryStore.shared)
    .environmentObject(SpeechService.shared)
    .environmentObject(SettingsStore.shared)
}
