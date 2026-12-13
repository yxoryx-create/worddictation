import SwiftUI

/// 词库选择 + 范围/模式配置
///
/// 入口参数：
/// - preselectedBook：从 HomeView 词库列表进入时已选定，从"开始听写"进入时为 nil（需自己选）
struct WordBookSelectionView: View {

    @EnvironmentObject var libraryStore: WordLibraryStore
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var trainingProgress: TrainingProgressStore

    var preselectedBook: WordBook?

    @State private var selectedBookId: UUID?
    @State private var showStartSheet = false
    @State private var sessionWords: [Word] = []
    @State private var sessionKey: String?

    enum RangeMode: String, CaseIterable, Identifiable {
        case daily    = "每日计划"
        case all      = "全部"
        case due      = "到期复习"
        case slice    = "指定范围"
        case random   = "随机抽取"
        var id: String { rawValue }
    }

    /// 听写设置全部走 SettingsStore 持久化，进入/退出不再重置
    private var rangeMode: RangeMode {
        RangeMode(rawValue: settings.dictationRangeMode) ?? .daily
    }
    private var rangeModeBinding: Binding<RangeMode> {
        Binding(
            get: { RangeMode(rawValue: settings.dictationRangeMode) ?? .daily },
            set: { settings.dictationRangeMode = $0.rawValue }
        )
    }
    private var rangeStart: Int { settings.dictationRangeStart }
    private var rangeEnd: Int { settings.dictationRangeEnd }
    private var randomCount: Int { settings.dictationRandomCount }
    private var inputMode: QuizItem.InputMode { settings.inputMode }
    private var speakMode: QuizSession.SpeakMode { settings.speakMode }

    init(preselectedBook: WordBook? = nil) {
        self.preselectedBook = preselectedBook
    }

    private var selectedBook: WordBook? {
        libraryStore.allBooks.first { $0.id == selectedBookId }
    }

    /// 选择词库时同步记住，供下次进入及其它模块复用。
    /// 真正切换词库（非首次设定）时重置旧词库未完成的轮次：
    /// 清掉进行中的听写会话存档 + 三种训练进度，避免旧进度串到新词库。
    private var selectedBookBinding: Binding<UUID?> {
        Binding(
            get: { selectedBookId },
            set: { newValue in
                if let oldID = selectedBookId, let newID = newValue, oldID != newID,
                   let oldBook = libraryStore.book(by: oldID) {
                    ActiveSessionStore.shared.clear(bookID: oldBook.id)
                    trainingProgress.clear(book: oldBook, mode: .dictation)
                    trainingProgress.clear(book: oldBook, mode: .pronunciation)
                    trainingProgress.clear(book: oldBook, mode: .slideshow)
                }
                selectedBookId = newValue
                if let id = newValue, let book = libraryStore.book(by: id) {
                    settings.rememberBook(book)
                }
            }
        )
    }

    var body: some View {
        Form {
            bookSection
            if selectedBook != nil {
                rangeSection
                modeSection
                startSection
            }
        }
        .navigationTitle("听写设置")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .onAppear { setupDefaults() }
        .navigationDestination(isPresented: $showStartSheet) {
            if let book = selectedBook, !sessionWords.isEmpty {
                DictationView(book: book, words: sessionWords,
                              inputMode: inputMode, speakMode: speakMode,
                              tracksPlan: rangeMode == .daily,
                              sessionKey: sessionKey)
            }
        }
    }

    // MARK: - Sections

    private var bookSection: some View {
        Section("词库") {
            if let pre = preselectedBook {
                // 已预选，仅展示
                row(book: pre)
            } else if libraryStore.allBooks.isEmpty {
                Text("暂无词库，请先恢复内置词库或导入自定义词库。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Picker("选择词库", selection: selectedBookBinding) {
                    ForEach(libraryStore.allBooks) { book in
                        Text("\(book.name) (\(book.count))").tag(book.id as UUID?)
                    }
                }
            }
        }
    }

    private func row(book: WordBook) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(book.name).font(.body)
                Text("\(book.count) 词 · \(book.level.displayName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var rangeSection: some View {
        Section("范围") {
            Picker("范围", selection: rangeModeBinding) {
                ForEach(RangeMode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)

            switch rangeMode {
            case .daily:
                VStack(alignment: .leading, spacing: 4) {
                    Text("今日共 \(dailyPlanCount()) 题（新词 \(min(newWordCount(in: selectedBook), settings.dailyNewWordCount)) + 跨词库复习 \(ReviewStore.shared.dueCount(in: ReviewStore.shared.allKnownWords))）")
                        .font(.caption)
                    Text("新词数按设置（不含复习词）；复习词来自全部词库，任意词库到期都要复习")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text("每日新词数量可在「设置」中用文本框输入（仅影响听写）")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            case .all:
                Text("共 \(selectedBook?.count ?? 0) 词，全部听写")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .due:
                VStack(alignment: .leading, spacing: 4) {
                    Text("全部词库到期 \(ReviewStore.shared.dueCount(in: ReviewStore.shared.allKnownWords)) 词")
                        .font(.caption)
                    Text("跨词库共享复习：任意词库答对到期的词都在这里，与当前选择的词库无关")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            case .slice:
                NumberInputRow(title: "起始序号",
                               value: $settings.dictationRangeStart,
                               range: 1...max(1, selectedBook?.count ?? 1))
                NumberInputRow(title: "结束序号",
                               value: $settings.dictationRangeEnd,
                               range: 1...max(1, selectedBook?.count ?? 1))
                Text("共 \(selectedBook?.count ?? 0) 词，序号越界自动收敛")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            case .random:
                NumberInputRow(title: "抽取词数",
                               value: $settings.dictationRandomCount,
                               range: 1...max(1, selectedBook?.count ?? 1), unit: "词")
            }
        }
    }

    @ViewBuilder
    private var modeSection: some View {
        Section("输入方式") {
            Picker("输入", selection: settings.inputModeBinding) {
                Text("键盘输入").tag(QuizItem.InputMode.keyboard)
                Text("手写识别").tag(QuizItem.InputMode.handwriting)
                Text("选择题").tag(QuizItem.InputMode.multipleChoice)
            }
            .pickerStyle(.segmented)
        }
        Section("朗读内容") {
            Picker("朗读", selection: settings.speakModeBinding) {
                ForEach(QuizSession.SpeakMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(.menu)
        }
    }

    private var startSection: some View {
        Section {
            Button {
                guard let book = selectedBook else { return }
                // sessionKey 由「词库 + 范围配置」决定；同配置退出后再进恢复同一份会话
                let key = "dictation|\(book.id.uuidString)|\(rangeMode.rawValue)|\(rangeStart)-\(rangeEnd)|\(randomCount)|\(settings.dailyNewWordCount)|\(inputMode.rawValue)|\(speakMode.rawValue)"
                // 已有未完成会话时直接用整份存档，不重新生成词表（避免进度/提示被重置）
                if let saved = ActiveSessionStore.shared.resume(key: key) {
                    sessionWords = saved.session.items.map { $0.word }
                } else if rangeMode == .daily {
                    // daily：新词按设置数量 + 全部词库到期复习词（不占新词名额）
                    let reviewPool = ReviewStore.shared.allKnownWords
                    let plan = ReviewStore.shared.dailyPlan(
                        newWordsFrom: book.words,
                        reviewPool: reviewPool,
                        newCount: settings.dailyNewWordCount
                    )
                    // 拿整组词（不是剩余词），让首轮进度分母是完整组数；词池用全部词库以容纳跨库复习词
                    let group = trainingProgress.currentGroup(
                        from: book,
                        mode: .dictation,
                        count: max(1, settings.dailyNewWordCount),
                        plannedWords: plan,
                        wordPool: reviewPool.isEmpty ? book.words : reviewPool
                    )
                    sessionWords = group.words
                } else {
                    sessionWords = pickedWords(from: book) ?? []
                }
                sessionKey = key
                showStartSheet = !sessionWords.isEmpty
            } label: {
                HStack {
                    Spacer()
                    Label("开始听写", systemImage: "play.fill")
                    Spacer()
                }
                .font(.headline)
            }
            .disabled(selectedBook == nil || pickedWords(from: selectedBook!)?.isEmpty ?? true)
        }
    }

    // MARK: - 逻辑

    private func setupDefaults() {
        if selectedBookId == nil {
            // 从词库行点进来用它预选；否则恢复上次保存的选择
            let id = preselectedBook?.id ?? settings.resolvedBookID(in: libraryStore.allBooks)
            selectedBookId = id
            if let book = libraryStore.allBooks.first(where: { $0.id == id }) {
                settings.rememberBook(book)
            }
        }
        // 输入方式/朗读内容/范围均已在 SettingsStore 中持久化，这里只做越界收敛
        if let book = selectedBook {
            if settings.dictationRangeEnd > book.count { settings.dictationRangeEnd = book.count }
            if settings.dictationRangeStart > book.count { settings.dictationRangeStart = 1 }
            if settings.dictationRandomCount > book.count { settings.dictationRandomCount = book.count }
        }
    }

    private func newWordCount(in book: WordBook?) -> Int {
        guard let book = book else { return 0 }
        return book.words.filter { ReviewStore.shared.isNew($0) }.count
    }

    private func dailyPlanCount() -> Int {
        guard let book = selectedBook else { return 0 }
        return ReviewStore.shared.dailyPlan(
            newWordsFrom: book.words,
            reviewPool: ReviewStore.shared.allKnownWords,
            newCount: settings.dailyNewWordCount
        ).count
    }

    private func pickedWords(from book: WordBook) -> [Word]? {
        switch rangeMode {
        case .daily:  return ReviewStore.shared.dailyPlan(
                                    newWordsFrom: book.words,
                                    reviewPool: ReviewStore.shared.allKnownWords,
                                    newCount: settings.dailyNewWordCount)
        case .all:    return book.words
        case .due:    return ReviewStore.shared.dueWords(from: ReviewStore.shared.allKnownWords)
        case .slice:  return book.slice(from: rangeStart, to: rangeEnd)
        case .random: return book.random(randomCount)
        }
    }
}

#Preview {
    NavigationStack {
        WordBookSelectionView()
    }
    .environmentObject(WordLibraryStore.shared)
    .environmentObject(SpeechService.shared)
    .environmentObject(SettingsStore.shared)
}
