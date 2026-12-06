import SwiftUI

/// 发音跟读设置：选词库、选范围、说明识别方式
struct PronunciationSetupView: View {

    @EnvironmentObject var libraryStore: WordLibraryStore

    @State private var selectedBookId: UUID?
    @State private var rangeMode: RangeMode = .all
    @State private var showPractice = false
    @State private var practiceWords: [Word] = []

    enum RangeMode: String, CaseIterable, Identifiable {
        case all = "全部单词"
        case first20 = "前 20 个"
        case random10 = "随机 10 个"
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
                    Picker("词库", selection: $selectedBookId) {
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
            }

            Section("说明") {
                Text("App 显示中文释义，你读出对应英文。停止朗读后，系统会识别文本并与标准单词匹配。")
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
        .onAppear {
            if selectedBookId == nil {
                selectedBookId = libraryStore.allBooks.first?.id
            }
        }
        .navigationDestination(isPresented: $showPractice) {
            PronunciationView(words: practiceWords)
        }
    }

    private var selectedBook: WordBook? {
        guard let id = selectedBookId else { return nil }
        return libraryStore.book(by: id)
    }

    private func startPractice() {
        guard let book = selectedBook, !book.words.isEmpty else { return }
        switch rangeMode {
        case .all:
            practiceWords = book.words
        case .first20:
            practiceWords = Array(book.words.prefix(20))
        case .random10:
            practiceWords = book.random(10)
        }
        showPractice = true
    }
}
