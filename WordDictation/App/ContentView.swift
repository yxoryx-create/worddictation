import SwiftUI

/// 根视图：TabView 分三个入口 —— 听写 / 历史 / 设置
struct ContentView: View {

    @EnvironmentObject var libraryStore: WordLibraryStore
    @EnvironmentObject var historyStore: HistoryStore
    /// 听写导航栈由控制器统一管理：新一轮/返回首页都要清空旧栈，不能层层压栈
    @StateObject private var flow = DictationFlowController()

    var body: some View {
        TabView(selection: $flow.selectedTab) {
            NavigationStack(path: $flow.path) {
                HomeView()
                    .navigationDestination(for: DictationFlowController.Route.self) { route in
                        DictationView(book: route.book,
                                      words: route.words,
                                      inputMode: route.inputMode,
                                      speakMode: route.speakMode,
                                      tracksPlan: route.tracksPlan)
                    }
            }
            .tabItem {
                Label("听写", systemImage: "speaker.wave.2.fill")
            }
            .tag(0)

            NavigationStack {
                HistoryView()
            }
            .tabItem {
                Label("历史", systemImage: "clock.arrow.circlepath")
            }
            .tag(1)

            NavigationStack {
                SettingsView()
            }
            .tabItem {
                Label("设置", systemImage: "gearshape.fill")
            }
            .tag(2)
        }
        .tint(.blue)
        .environmentObject(flow)
    }
}

/// 听写流程导航控制器。
/// 结果页的「下一轮 / 再来一组 / 重练错题」必须丢弃旧的听写页 + 结果页，
/// 再从首页压入新一轮；否则退出新一轮会回到旧结果页，返回首页会回到上一轮最后一词。
@MainActor
final class DictationFlowController: ObservableObject {

    struct Route: Hashable {
        let book: WordBook
        let words: [Word]
        let inputMode: QuizItem.InputMode
        let speakMode: QuizSession.SpeakMode
        let tracksPlan: Bool
    }

    @Published var path = NavigationPath()
    @Published var selectedTab = 0

    /// 从任意位置开启新一轮听写：清空整条栈后只保留「首页 → 新一轮」
    func start(book: WordBook,
               words: [Word],
               inputMode: QuizItem.InputMode,
               speakMode: QuizSession.SpeakMode,
               tracksPlan: Bool) {
        guard !words.isEmpty else { return }
        selectedTab = 0
        path = NavigationPath()
        path.append(Route(book: book,
                          words: words,
                          inputMode: inputMode,
                          speakMode: speakMode,
                          tracksPlan: tracksPlan))
    }

    /// 结果页「返回首页」：直接回到听写首页，不再经过上一轮的最后一词
    func goHome() {
        selectedTab = 0
        path = NavigationPath()
    }
}

#Preview {
    ContentView()
    .environmentObject(WordLibraryStore.shared)
    .environmentObject(HistoryStore.shared)
    .environmentObject(SpeechService.shared)
    .environmentObject(SettingsStore.shared)
}
