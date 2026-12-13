import SwiftUI

/// 发音跟读设置：选词库、独立范围（默认全部）、说明识别方式
struct PronunciationSetupView: View {

    @EnvironmentObject var libraryStore: WordLibraryStore
    @EnvironmentObject var trainingProgress: TrainingProgressStore
    @EnvironmentObject var settings: SettingsStore

    @State private var selectedBookId: UUID?
    @State private var rangeMode: RangeMode = .all
    @State private var firstCount: Int = 20
    @State private var rangeStart: Int = 1
    @State private var rangeEnd: Int = 20
    @State private var showPractice = false
    @State private var practiceWords: [Word] = []

    /// 跟读自己的范围设置，与听写的「每日新词数」完全无关
    enum RangeMode: String, CaseIterable, Identifiable {
        case all      = "全部"
        case firstN   = "前 N 个"
        case slice    = "指定范围"
        var id: String { rawValue }
    }

    var body: some View {
        Form {
            Section("选择词库") {
                if libraryStore.allBooks.isEmpty {
                    Text("暂无词库，请先导入自定义词库或恢复内置词库。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Picker("词库", selection: bookBinding) {
                        ForEach(libraryStore.allBooks) { book in
                            Text("\(book.name)（\(book.count) 词）")
                                .tag(Optional(book.id))
                        }
                    }
                }
            }

            Section("练习范围") {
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

            Section("说明") {
                Text("App 显示中文释义，你读出对应英文。说完停约 1 秒后自动识别并判定，匹配成功会自动进入下一词。")
                Text("语音识别由 iOS 系统提供：支持设备上识别时优先本地，否则可能联网。音频不会上传到本应用服务器。")
                Text("这是跟读识别，不是专业音素评分。同音词或识别误差可能造成误判，可使用「我读对了」自评。")
            }

            Section {
                Button {
                    startPractice()
                } label: {
                    Label("开始跟读", systemImage: "mic.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(selectedBook?.words.isEmpty ?? true)
            }
        }
        .navigationTitle("发音跟读")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .onAppear { setupDefaults() }
        .navigationDestination(isPresented: $showPractice) {
            if let book = selectedBook {
                PronunciationView(book: book, words: practiceWords)
            }
        }
    }

    private var selectedBook: WordBook? {
        guard let id = selectedBookId else { return nil }
        return libraryStore.book(by: id)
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

    private func setupDefaults() {
        if selectedBookId == nil {
            selectedBookId = settings.resolvedBookID(in: libraryStore.allBooks)
        }
        guard let count = selectedBook?.count, count > 0 else { return }
        // 选定范围时默认仍是全部，避免一进入就被固定数量截断
        if firstCount > count { firstCount = count }
        if rangeEnd > count { rangeEnd = count }
        if rangeStart > count { rangeStart = 1 }
    }

    /// 范围内的词；空数组代表「全部」，由 TrainingProgressStore 回退到整个词库
    private func scopedWords(from book: WordBook) -> [Word] {
        switch rangeMode {
        case .all:    return []
        case .firstN: return Array(book.words.prefix(firstCount))
        case .slice:  return book.slice(from: min(rangeStart, rangeEnd),
                                        to: max(rangeStart, rangeEnd))
        }
    }

    private func startPractice() {
        guard let book = selectedBook, !book.words.isEmpty else { return }
        let scope = scopedWords(from: book)
        let count = scope.isEmpty ? book.count : scope.count
        practiceWords = trainingProgress.nextGroup(from: book,
                                                   mode: .pronunciation,
                                                   count: count,
                                                   plannedWords: scope)
        showPractice = !practiceWords.isEmpty
    }
}
