import SwiftUI

/// 幻灯片展示设置：选词库、范围、显示内容、朗读与自动播放
struct SlideshowSetupView: View {

    @EnvironmentObject var libraryStore: WordLibraryStore
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var trainingProgress: TrainingProgressStore

    @State private var selectedBookId: UUID?
    @State private var wordCount: Int = 10
    @State private var showWord = true
    @State private var showPhonetic = true
    @State private var showMeaning = true
    @State private var showExample = true
    @State private var speakEnabled = true
    @State private var autoPlay = true
    @State private var intervalSeconds = 5
    @State private var showSlideshow = false
    @State private var sessionWords: [Word] = []

    private var selectedBook: WordBook? {
        libraryStore.allBooks.first { $0.id == selectedBookId }
    }

    private var words: [Word] {
        guard let book = selectedBook else { return [] }
        return Array(book.words.prefix(wordCount))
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
                Stepper("展示前 \(wordCount) 词",
                        value: $wordCount,
                        in: 1...max(1, selectedBook?.count ?? 1))
                Text("共 \(selectedBook?.count ?? 0) 词")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
                    let plan = ReviewStore.shared.dailyPlan(from: book.words,
                                                            newCount: settings.dailyNewWordCount)
                    sessionWords = trainingProgress.nextGroup(from: book,
                                                              mode: .slideshow,
                                                              count: wordCount,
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
                .disabled(words.isEmpty)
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
        if let count = selectedBook?.count {
            wordCount = min(wordCount, max(1, count))
        }
    }
}
