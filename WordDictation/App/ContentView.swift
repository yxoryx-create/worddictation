import SwiftUI

/// 根视图：TabView 分三个入口 —— 听写 / 历史 / 设置
struct ContentView: View {

    @EnvironmentObject var libraryStore: WordLibraryStore
    @EnvironmentObject var historyStore: HistoryStore
    /// 听写导航栈由控制器统一管理：新一轮/返回首页都要清空旧栈，不能层层压栈
    @StateObject private var flow = DictationFlowController()

    var body: some View {
        TabView(selection: $flow.selectedTab) {
            NavigationStack(path: $flow.dictationPath) {
                HomeView()
                    .navigationDestination(for: DictationFlowController.Route.self) { route in
                        destination(for: route)
                    }
            }
            .tabItem {
                Label("听写", systemImage: "speaker.wave.2.fill")
            }
            .tag(0)

            NavigationStack(path: $flow.historyPath) {
                HistoryView()
                    .navigationDestination(for: DictationFlowController.Route.self) { route in
                        destination(for: route)
                    }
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

    /// 所有页面跳转统一走导航路径：List 里不再用 NavigationLink，就不会出现右侧 `>` 箭头
    @ViewBuilder
    private func destination(for route: DictationFlowController.Route) -> some View {
        switch route {
        case .dictation(let book, let words, let inputMode, let speakMode, let tracksPlan, let sessionKey):
            DictationView(book: book,
                          words: words,
                          inputMode: inputMode,
                          speakMode: speakMode,
                          tracksPlan: tracksPlan,
                          sessionKey: sessionKey)
        case .wordBookSelection(let book):
            WordBookSelectionView(preselectedBook: book)
        case .pronunciationSetup:
            PronunciationSetupView()
        case .slideshowSetup:
            SlideshowSetupView()
        case .importCSV:
            ImportView()
        case .result(let session):
            ResultView(session: session)
        }
    }
}

/// 导航控制器。
/// - 首页/历史的普通跳转用 `navigate` 追加路径，List 行改用 Button，去掉系统 `>`。
/// - 结果页的「下一轮 / 再来一组 / 重练错题」必须清空旧栈再从首页压入新一轮；
///   否则退出新一轮会回到旧结果页，返回首页会回到上一轮最后一词。
@MainActor
final class DictationFlowController: ObservableObject {

    enum Route: Hashable {
        case dictation(book: WordBook,
                       words: [Word],
                       inputMode: QuizItem.InputMode,
                       speakMode: QuizSession.SpeakMode,
                       tracksPlan: Bool,
                       sessionKey: String?)
        case wordBookSelection(WordBook?)
        case pronunciationSetup
        case slideshowSetup
        case importCSV
        case result(QuizSession)
    }

    @Published var dictationPath = NavigationPath()
    @Published var historyPath = NavigationPath()
    @Published var selectedTab = 0

    /// 普通页面跳转（不重置已有栈）
    func navigate(to route: Route, tab: Int = 0) {
        if tab == 1 {
            historyPath.append(route)
        } else {
            dictationPath.append(route)
        }
    }

    /// 从任意位置开启新一轮听写：清空所有旧栈后只保留「首页 → 新一轮」
    func start(book: WordBook,
               words: [Word],
               inputMode: QuizItem.InputMode,
               speakMode: QuizSession.SpeakMode,
               tracksPlan: Bool,
               sessionKey: String? = nil) {
        guard !words.isEmpty else { return }
        selectedTab = 0
        dictationPath = NavigationPath()
        historyPath = NavigationPath()
        dictationPath.append(Route.dictation(book: book,
                                             words: words,
                                             inputMode: inputMode,
                                             speakMode: speakMode,
                                             tracksPlan: tracksPlan,
                                             sessionKey: sessionKey))
    }

    /// 结果页「返回首页」：直接回到听写首页，不再经过上一轮的最后一词
    func goHome() {
        selectedTab = 0
        dictationPath = NavigationPath()
        historyPath = NavigationPath()
    }
}

#Preview {
    ContentView()
    .environmentObject(WordLibraryStore.shared)
    .environmentObject(HistoryStore.shared)
    .environmentObject(SpeechService.shared)
    .environmentObject(SettingsStore.shared)
}
