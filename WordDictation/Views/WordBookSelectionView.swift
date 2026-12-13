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
        get { RangeMode(rawValue: settings.dictationRangeMode) ?? .daily }
        set { settings.dictationRangeMode = newValue.rawValue }
    }
    private var rangeModeBinding: Binding<RangeMode> {
        Binding(get: { self.rangeMode }, set: { self.rangeMode = $0 })
    }
    private var rangeStart: Int {
        get { settings.dictationRangeStart }
        set { settings.dictationRangeStart = newValue }
    }
    private var rangeEnd: Int {
        get { settings.dictationRangeEnd }
        set { settings.dictationRangeEnd = newValue }
    }
    private var randomCount: Int {
        get { settings.dictationRandomCount }
        set { settings.dictationRandomCount = newValue }
    }
    private var inputMode: QuizItem.InputMode {
        get { settings.inputMode }
        set { settings.inputMode = newValue }
    }
    private var speakMode: QuizSession.SpeakMode {
        get { settings.speakMode }
        set { settings.speakMode = newValue }
    }

    init(preselectedBook: WordBook? = nil) {
        self.preselectedBook = preselectedBook
    }

    private var selectedBook: WordBook? {
        libraryStore.allBooks.first { $0.id == selectedBookId }
    }

    /// 选择词库时同步记住，供下次进入及其它模块复用
    private var selectedBookBinding: Binding<UUID?> {
        Binding(
            get: { selectedBookId },
            set: { newValue in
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
                              tracksPlan: rangeMode == .daily)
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
                    Text("今日共 \(dailyPlanCount()) 题（到期复习优先 + 新词补足）")
                        .font(.caption)
                    Text("新词 \(newWordCount(in: selectedBook)) 个 · 待复习 \(ReviewStore.shared.dueCount(in: selectedBook?.words ?? [])) 个，共 \(dailyPlanCount()) 题")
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
                    Text("当前到期 \(ReviewStore.shared.dueCount(in: selectedBook?.words ?? [])) 词")
                        .font(.caption)
                    Text("答对的词按遗忘曲线安排下次出现，未到期的不参与")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            case .slice:
                NumberInputRow(title: "起始序号",
                               value: Binding(get: { self.rangeStart }, set: { self.rangeStart = $0 }),
                               range: 1...max(1, selectedBook?.count ?? 1))
                NumberInputRow(title: "结束序号",
                               value: Binding(get: { self.rangeEnd }, set: { self.rangeEnd = $0 }),
                               range: 1...max(1, selectedBook?.count ?? 1))
                Text("共 \(selectedBook?.count ?? 0) 词，序号越界自动收敛")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            case .random:
                NumberInputRow(title: "抽取词数",
                               value: Binding(get: { self.randomCount }, set: { self.randomCount = $0 }),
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
                if rangeMode == .daily {
                    sessionWords = trainingProgress.nextGroup(
                        from: book,
                        mode: .dictation,
                        count: max(1, settings.dailyNewWordCount),
                        plannedWords: ReviewStore.shared.dailyPlan(
                            from: book.words,
                            newCount: settings.dailyNewWordCount
                        )
                    )
                } else {
                    sessionWords = pickedWords(from: book) ?? []
                }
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
            if rangeEnd > book.count { rangeEnd = book.count }
            if rangeStart > book.count { rangeStart = 1 }
            if randomCount > book.count { randomCount = book.count }
        }
    }

    private func newWordCount(in book: WordBook?) -> Int {
        guard let book = book else { return 0 }
        return book.words.filter { ReviewStore.shared.isNew($0) }.count
    }

    private func dailyPlanCount() -> Int {
        guard let book = selectedBook else { return 0 }
        return ReviewStore.shared.dailyPlan(from: book.words,
                                            newCount: settings.dailyNewWordCount).count
    }

    private func pickedWords(from book: WordBook) -> [Word]? {
        switch rangeMode {
        case .daily:  return ReviewStore.shared.dailyPlan(from: book.words,
                                                          newCount: settings.dailyNewWordCount)
        case .all:    return book.words
        case .due:    return ReviewStore.shared.dueWords(from: book.words)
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
