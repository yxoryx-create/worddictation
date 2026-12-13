import SwiftUI

/// 幻灯片展示设置：选词库、独立范围（默认全部）、显示内容、朗读与自动播放
struct SlideshowSetupView: View {

    @EnvironmentObject var libraryStore: WordLibraryStore
    @EnvironmentObject var trainingProgress: TrainingProgressStore

    @State private var selectedBookId: UUID?
    @State private var rangeMode: RangeMode = .all
    @State private var firstCount: Int = 10
    @State private var rangeStart: Int = 1
    @State private var rangeEnd: Int = 20
    @State private var showWord = true
    @State private var showPhonetic = true
    @State private var showMeaning = true
    @State private var showExample = true
    @State private var speakEnabled = true
    @State private var autoPlay = true
    @State private var intervalSeconds = 5
    @State private var showSlideshow = false
    @State private var sessionWords: [Word] = []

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
                Picker("选择词库", selection: $selectedBookId) {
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
                Toggle("单词", isOn: $showWord)
                Toggle("音标", isOn: $showPhonetic)
                Toggle("词义", isOn: $showMeaning)
                Toggle("例句", isOn: $showExample)
            }

            Section("朗读与播放") {
                Toggle("朗读", isOn: $speakEnabled)
                Toggle("自动播放", isOn: $autoPlay)
                if autoPlay {
                    Stepper("每 \(intervalSeconds) 秒切换",
                            value: $intervalSeconds,
                            in: 2...20)
                }
            }

            Section {
                Button {
                    guard let book = selectedBook else { return }
                    let scope = scopedWords
                    // 默认全部时传空计划，让续接逻辑回退到整个词库，彻底脱离每日新词数
                    let plan = rangeMode == .all ? [] : scope
                    sessionWords = trainingProgress.nextGroup(from: book,
                                                              mode: .slideshow,
                                                              count: scope.count,
                                                              plannedWords: plan)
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
                          showWord: showWord,
                          showPhonetic: showPhonetic,
                          showMeaning: showMeaning,
                          showExample: showExample,
                          speakEnabled: speakEnabled,
                          autoPlay: autoPlay,
                          intervalSeconds: intervalSeconds)
        }
    }

    private func setupDefaults() {
        if selectedBookId == nil {
            selectedBookId = libraryStore.allBooks.first?.id
        }
        guard let count = selectedBook?.count, count > 0 else { return }
        // 切到指定范围时默认从全量起，用户按需在文本框里改
        if firstCount > count { firstCount = count }
        if rangeEnd > count { rangeEnd = count }
        if rangeStart > count { rangeStart = 1 }
    }
}
