import SwiftUI
import Foundation

/// 全屏幻灯片：整屏展示单词 / 音标 / 词义 / 例句并朗读
struct SlideshowView: View {

    let book: WordBook
    let words: [Word]
    /// 本次进入的起始位置（之前已完成的词数），往回翻不允许越过它
    private let startIndex: Int

    /// 当前展示位置（等于训练计划里已完成的词数，续接时从中间开始）
    @State private var index: Int
    @State private var showWord: Bool
    @State private var showPhonetic: Bool
    @State private var showMeaning: Bool
    @State private var showExample: Bool
    @State private var speakEnabled: Bool
    @State private var autoPlay: Bool
    @State private var intervalSeconds: Int
    @State private var wordFontSize: Double
    @State private var timer: Timer? = nil

    @EnvironmentObject var speech: SpeechService
    @EnvironmentObject var trainingProgress: TrainingProgressStore
    @Environment(\.dismiss) private var dismiss

    init(book: WordBook,
         words: [Word],
         startIndex: Int = 0,
         showWord: Bool,
         showPhonetic: Bool,
         showMeaning: Bool,
         showExample: Bool,
         speakEnabled: Bool,
         autoPlay: Bool,
         intervalSeconds: Int,
         wordFontSize: Double = 64) {
        self.book = book
        self.words = words
        self.startIndex = min(max(startIndex, 0), max(0, words.count - 1))
        _index = State(initialValue: self.startIndex)
        _showWord = State(initialValue: showWord)
        _showPhonetic = State(initialValue: showPhonetic)
        _showMeaning = State(initialValue: showMeaning)
        _showExample = State(initialValue: showExample)
        _speakEnabled = State(initialValue: speakEnabled)
        _autoPlay = State(initialValue: autoPlay)
        _intervalSeconds = State(initialValue: intervalSeconds)
        _wordFontSize = State(initialValue: wordFontSize)
    }

    private var currentWord: Word {
        guard !words.isEmpty else { return Word(spelling: "", meaning: "") }
        return words[min(max(index, 0), words.count - 1)]
    }

    /// 按当前显示内容决定朗读范围
    private var speakMode: QuizSession.SpeakMode {
        if showMeaning && showExample { return .all }
        if showMeaning { return .wordAndMeaning }
        if showExample { return .wordAndExample }
        return .wordOnly
    }

    var body: some View {
        GeometryReader { geo in
            // 横屏可用高度很小：压缩间距、字号和卡片高度，避免上下被裁
            let compact = geo.size.height < 500
            ZStack {
                LinearGradient(colors: [Color(.systemBackground), Color.blue.opacity(0.12)],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()

                VStack(spacing: compact ? 8 : 16) {
                    toolbar
                    if !compact { Spacer(minLength: 8) }
                    contentCard(compact: compact)
                    if !compact { Spacer(minLength: 8) }
                    controls
                    progressText
                }
                .padding(compact ? 12 : 16)
            }
        }
        .onAppear {
            showCurrent()
            scheduleNext()
        }
        .onDisappear {
            speech.stop()
            timer?.invalidate()
            timer = nil
        }
        .onChange(of: index) { _ in
            showCurrent()
            scheduleNext()
        }
        .onChange(of: autoPlay) { _ in scheduleNext() }
        .onChange(of: intervalSeconds) { _ in scheduleNext() }
        .onChange(of: speakEnabled) { _ in showCurrent() }
        .onChange(of: speakMode) { _ in showCurrent() }
    }

    // MARK: - 顶部工具栏

    private var toolbar: some View {
        HStack(spacing: 20) {
            Button { dismiss() } label: {
                Image(systemName: "xmark.circle.fill").font(.title2)
            }
            Spacer()
            Button { advance(-1) } label: {
                Image(systemName: "chevron.left.circle").font(.title2)
            }
            Button { autoPlay.toggle() } label: {
                Image(systemName: autoPlay ? "pause.circle.fill" : "play.circle.fill")
                    .font(.title2)
            }
            Button { advance(1) } label: {
                Image(systemName: "chevron.right.circle").font(.title2)
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.blue)
    }

    // MARK: - 内容卡片

    private func contentCard(compact: Bool) -> some View {
        VStack(spacing: compact ? 8 : 24) {
            if showWord && !currentWord.spelling.isEmpty {
                // 横屏高度有限：按设定字号的 0.6 倍显示，保证用户调节在两种方向都生效
                let displayed = compact ? max(22, wordFontSize * 0.6) : wordFontSize
                Text(currentWord.spelling)
                    .font(.system(size: displayed, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.4)
                    .lineLimit(1)
            }
            if showPhonetic && !currentWord.phonetic.isEmpty {
                Text(currentWord.phonetic)
                    .font(compact ? .subheadline : .title3)
                    .foregroundStyle(.secondary)
            }
            if showMeaning && !currentWord.meaning.isEmpty {
                Text("\(currentWord.partOfSpeech) \(currentWord.meaning)")
                    .font(compact ? .headline : .title)
                    .fontWeight(.semibold)
            }
            if showExample && !currentWord.example.isEmpty {
                Text(currentWord.example)
                    .font(compact ? .subheadline : .title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(compact ? 2 : nil)
            }
        }
        .frame(maxWidth: .infinity, minHeight: compact ? 0 : 320, maxHeight: .infinity)
        .padding(compact ? 16 : 32)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: compact ? 16 : 24))
        .contentShape(Rectangle())
        .onTapGesture { advance(1) }
    }

    // MARK: - 底部控制

    private var controls: some View {
        HStack(spacing: 10) {
            PillToggle(title: "词", isOn: $showWord)
            PillToggle(title: "音标", isOn: $showPhonetic)
            PillToggle(title: "义", isOn: $showMeaning)
            PillToggle(title: "例句", isOn: $showExample)
            PillToggle(title: "朗读", isOn: $speakEnabled)
            PillToggle(title: "自动", isOn: $autoPlay)
        }
    }

    private var progressText: some View {
        Text(words.isEmpty ? "无单词" : "第 \(index + 1) / \(words.count) 词\(autoPlay ? " · 每 \(intervalSeconds) 秒" : "")")
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    // MARK: - 逻辑

    private func showCurrent() {
        if speakEnabled {
            speech.speakByMode(word: currentWord, mode: speakMode)
        } else {
            speech.stop()
        }
    }

    private func scheduleNext() {
        timer?.invalidate()
        timer = nil
        guard autoPlay, words.count > 1 else { return }
        timer = Timer.scheduledTimer(withTimeInterval: Double(intervalSeconds),
                                     repeats: false) { _ in
            DispatchQueue.main.async { advance(1) }
        }
    }

    private func advance(_ delta: Int) {
        guard !words.isEmpty else { return }
        if delta > 0 {
            // 只有真正推进到下一个词时才计入训练进度；到队尾则循环回首词重新累计
            if index + 1 >= words.count {
                trainingProgress.clear(book: book, mode: .slideshow)
                index = startIndex
            } else {
                trainingProgress.completeCurrentWord(book: book, mode: .slideshow)
                index += 1
            }
        } else {
            // 往回翻不越过本次进入的起点，避免与训练进度的已完成数错位
            index = max(startIndex, index - 1)
        }
    }
}

// MARK: - 小组件

private struct PillToggle: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        Button { isOn.toggle() } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(isOn ? Color.blue : Color.gray.opacity(0.18))
                .foregroundStyle(isOn ? Color.white : Color.primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
