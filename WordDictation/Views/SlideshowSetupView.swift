import SwiftUI

/// 幻灯片展示设置：选词库、独立范围（默认全部）、显示内容、朗读与自动播放
struct SlideshowSetupView: View {

    @EnvironmentObject var libraryStore: WordLibraryStore
    @EnvironmentObject var trainingProgress: TrainingProgressStore
    @EnvironmentObject var settings: SettingsStore

    @State private var selectedBookId: UUID?
    @State private var rangeMode: RangeMode = .all
    @State private var firstCount: Int = 10
    @State private var rangeStart: Int = 1
    @State private var rangeEnd: Int = 20
    @State private var showSlideshow = false
    @State private var sessionWords: [Word] = []
    @State private var slideshowStartIndex: Int = 0

    /// 展示自己的范围设置，与听写的「每日新词数」完全无关
    enum RangeMode: String, CaseIterable, Identifiable {
        case all      = "全部"
        case firstN   = "前 N 词"
        case slice    = "指定范围"
        var id: String { rawValue }
    }

    private var selectedBook: WordBook? {
        libraryStore.allBooks.first { $0.id == selectedBookId }
    }

    /// 幻灯片显示/播放设置全部走 SettingsStore 持久化，退出重进不回默认值
    private var showWord: Bool {
        get { settings.slideshowShowWord }
        set { settings.slideshowShowWord = newValue }
    }
    private var showPhonetic: Bool {
        get { settings.slideshowShowPhonetic }
        set { settings.slideshowShowPhonetic = newValue }
    }
    private var showMeaning: Bool {
        get { settings.slideshowShowMeaning }
        set { settings.slideshowShowMeaning = newValue }
    }
    private var showExample: Bool {
        get { settings.slideshowShowExample }
        set { settings.slideshowShowExample = newValue }
    }
    private var speakEnabled: Bool {
        get { settings.slideshowSpeakEnabled }
        set { settings.slideshowSpeakEnabled = newValue }
    }
    private var autoPlay: Bool {
        get { settings.slideshowAutoPlay }
        set { settings.slideshowAutoPlay = newValue }
    }
    private var intervalSeconds: Int {
        get { settings.slideshowIntervalSeconds }
        set { settings.slideshowIntervalSeconds = newValue }
    }
    private func boolBinding(_ get: @escaping () -> Bool,
                             set: @escaping (Bool) -> Void) -> Binding<Bool> {
        Binding(get: get, set: set)
    }

    private var bookBinding: Binding<UUID?> {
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

    /// 当前范围内的词（默认全部）
    private var scopedWords: [Word] {
        guard let book = selectedBook else { return [] }
        switch rangeMode {
        case .all:    return book.words
        case .firstN: return Array(book.words.prefix(firstCount))
        case .slice:  return book.slice(from: min(rangeStart, rangeEnd),
                                        to: max(rangeStart, rangeEnd))
        }
    }

    var body: some View {
        Form {
            Section("词库") {
                Picker("选择词库", selection: bookBinding) {
                    ForEach(libraryStore.allBooks) { book in
                        Text("\(book.name) (\(book.count))").tag(book.id as UUID?)
                    }
                }
            }

            Section("范围") {
                Picker("范围", selection: $rangeMode) {
                    ForEach(RangeMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                switch rangeMode {
                case .all:
                    Text("默认全部 \(selectedBook?.count ?? 0) 词，不受每日新词数限制")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                case .firstN:
                    NumberInputRow(title: "从开头取", value: $firstCount,
                                   range: 1...max(1, selectedBook?.count ?? 1),
                                   unit: "词")
                    Text("共 \(selectedBook?.count ?? 0) 词")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                case .slice:
                    NumberInputRow(title: "起始序号", value: $rangeStart,
                                   range: 1...max(1, selectedBook?.count ?? 1))
                    NumberInputRow(title: "结束序号", value: $rangeEnd,
                                   range: 1...max(1, selectedBook?.count ?? 1))
                    Text("共 \(selectedBook?.count ?? 0) 词，序号越界自动收敛")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Section("显示内容") {
                Toggle("单词", isOn: boolBinding({ self.showWord }, set: { self.showWord = $0 }))
                Toggle("音标", isOn: boolBinding({ self.showPhonetic }, set: { self.showPhonetic = $0 }))
                Toggle("词义", isOn: boolBinding({ self.showMeaning }, set: { self.showMeaning = $0 }))
                Toggle("例句", isOn: boolBinding({ self.showExample }, set: { self.showExample = $0 }))
            }

            Section("显示字号") {
                VStack(alignment: .leading) {
                    HStack {
                        Text("单词字号")
                        Spacer()
                        Text("\(Int(settings.slideshowWordFontSize)) pt")
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $settings.slideshowWordFontSize,
                           in: 28...120, step: 2) {
                        Text("单词字号")
                    } minimumValueLabel: {
                        Image(systemName: "textformat.size.smaller")
                    } maximumValueLabel: {
                        Image(systemName: "textformat.size.larger")
                    }
                    Text("只影响幻灯片里单词的大小；横屏会自动按比例缩小以防溢出。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Section("朗读与播放") {
                Toggle("朗读", isOn: boolBinding({ self.speakEnabled }, set: { self.speakEnabled = $0 }))
                Toggle("自动播放", isOn: boolBinding({ self.autoPlay }, set: { self.autoPlay = $0 }))
                if autoPlay {
                    Stepper("每 \(intervalSeconds) 秒切换",
                            value: Binding(get: { self.intervalSeconds }, set: { self.intervalSeconds = $0 }),
                            in: 2...20)
                }
            }

            Section {
                Button {
                    guard let book = selectedBook else { return }
                    let scope = scopedWords
                    // 默认全部时传空计划，让续接逻辑回退到整个词库，彻底脱离每日新词数
                    let plan = rangeMode == .all ? [] : scope
                    let group = trainingProgress.currentGroup(from: book,
                                                              mode: .slideshow,
                                                              count: scope.count,
                                                              plannedWords: plan)
                    sessionWords = group.words
                    slideshowStartIndex = group.startIndex
                    showSlideshow = !sessionWords.isEmpty
                } label: {
                    HStack {
                        Spacer()
                        Label("开始展示", systemImage: "rectangle.on.rectangle.angled")
                        Spacer()
                    }
                    .font(.headline)
                }
                .disabled(scopedWords.isEmpty)
            }

            Section {
                Text("展示时可随时切换显示内容、暂停、翻页或退出。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("幻灯片展示")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .onAppear { setupDefaults() }
        .fullScreenCover(isPresented: $showSlideshow) {
            SlideshowView(book: selectedBook ?? WordBook(name: "词库", level: .test, words: [], isBuiltIn: false),
                          words: sessionWords,
                          startIndex: slideshowStartIndex,
                          showWord: showWord,
                          showPhonetic: showPhonetic,
                          showMeaning: showMeaning,
                          showExample: showExample,
                          speakEnabled: speakEnabled,
                          autoPlay: autoPlay,
                          intervalSeconds: intervalSeconds,
                          wordFontSize: settings.slideshowWordFontSize)
        }
    }

    private func setupDefaults() {
        if selectedBookId == nil {
            selectedBookId = settings.resolvedBookID(in: libraryStore.allBooks)
        }
        guard let count = selectedBook?.count, count > 0 else { return }
        // 切到指定范围时默认从全量起，用户按需在文本框里改
        if firstCount > count { firstCount = count }
        if rangeEnd > count { rangeEnd = count }
        if rangeStart > count { rangeStart = 1 }
    }
}
