import SwiftUI

/// 发音跟读：显示中文释义 → 用户读英文 → 语音识别 → 文本匹配判定
struct PronunciationView: View {

    @EnvironmentObject var speech: SpeechService
    @EnvironmentObject var trainingProgress: TrainingProgressStore
    @Environment(\.dismiss) private var dismiss

    let book: WordBook
    let words: [Word]

    @StateObject private var viewModel: PronunciationViewModel
    @StateObject private var recognizer: SpeechRecognitionService

    @State private var showResult = false
    @State private var showAnswer = false
    @State private var showExample = false
    @State private var autoAdvanceWork: DispatchWorkItem?

    init(book: WordBook, words: [Word]) {
        self.book = book
        self.words = words
        _viewModel = StateObject(wrappedValue: PronunciationViewModel(words: words))
        _recognizer = StateObject(wrappedValue: SpeechRecognitionService())
    }

    var body: some View {
        VStack(spacing: 0) {
            progressBar
            ScrollView {
                VStack(spacing: 20) {
                    promptCard

                    if recognizer.isRecording {
                        recordingPanel
                    } else {
                        startButton
                    }

                    if let error = recognizer.errorMessage {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if viewModel.hasAttempted {
                        resultCard
                        if viewModel.isCorrect != true {
                            resultActions
                        } else {
                            Text("匹配成功，即将进入下一词…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text("先回忆并朗读英文单词，说完停约 1 秒自动判定。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding()
            }
        }
        .background(Color(.systemBackground))
        .navigationTitle("发音跟读")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .tabBar)
        .navigationBarItems(
            leading: Button("退出") {
                recognizer.cancel()
                speech.stop()
                dismiss()
            }
            .foregroundStyle(.red)
        )
        .onChange(of: viewModel.isCorrect) { newValue in
            if newValue == true { scheduleAutoAdvance() }
        }
        .onDisappear {
            autoAdvanceWork?.cancel()
            recognizer.cancel()
            speech.stop()
        }
        .navigationDestination(isPresented: $showResult) {
            PronunciationResultView(total: words.count,
                                    correctCount: viewModel.correctCount)
        }
    }

    // MARK: - 进度

    private var progressBar: some View {
        VStack(spacing: 4) {
            ProgressView(value: Double(viewModel.currentIndex),
                         total: Double(max(words.count, 1)))
                .tint(.blue)
            HStack {
                Text("第 \(min(viewModel.currentIndex + 1, words.count)) / \(words.count) 题")
                    .font(.caption)
                Spacer()
                Text("匹配 \(viewModel.correctCount) 题")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal)
            .padding(.bottom, 6)
        }
        .background(Color(.systemBackground))
    }

    // MARK: - 中文提示卡

    private var promptCard: some View {
        VStack(spacing: 12) {
            Text("请读出这个中文意思对应的英文单词")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            if !viewModel.currentWord.partOfSpeech.isEmpty {
                Text(viewModel.currentWord.partOfSpeech)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text(viewModel.currentWord.meaning)
                .font(.system(size: 36, weight: .bold))
                .multilineTextAlignment(.center)

            if showExample && !viewModel.currentWord.example.isEmpty {
                Divider()
                Text(viewModel.currentWord.example)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    // MARK: - 录音

    private var startButton: some View {
        Button {
            startRecording()
        } label: {
            Label("开始朗读", systemImage: "mic.fill")
                .font(.title3)
                .frame(maxWidth: .infinity)
                .padding()
        }
        .buttonStyle(.borderedProminent)
        .tint(.blue)
    }

    private var recordingPanel: some View {
        VStack(spacing: 12) {
            Image(systemName: "waveform")
                .font(.system(size: 44))
                .foregroundStyle(.red)
            Text("正在听…")
                .font(.title3.bold())
            Text(recognizer.recognizedText.isEmpty ? "请清晰朗读英文单词，说完后静音 1 秒自动判定" : recognizer.recognizedText)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button {
                recognizer.stop()
            } label: {
                Label("停止并判定", systemImage: "stop.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
        }
        .padding()
        .background(Color.red.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - 结果

    private var resultCard: some View {
        VStack(spacing: 10) {
            Label(viewModel.isCorrect == true ? "匹配成功" : "还需练习",
                  systemImage: viewModel.isCorrect == true ? "checkmark.circle.fill" : "xmark.circle.fill")
                .font(.title2.bold())
                .foregroundStyle(viewModel.isCorrect == true ? Color.green : Color.orange)

            Text("识别结果：\(viewModel.recognizedText)")
                .font(.body.weight(.medium))
                .multilineTextAlignment(.center)

            if showAnswer {
                VStack(spacing: 4) {
                    Text("标准答案：\(viewModel.currentWord.spelling)")
                        .font(.headline)
                    if !viewModel.currentWord.phonetic.isEmpty {
                        Text(viewModel.currentWord.phonetic)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 4)
            }

            // 识别后回放对比：标准读音 vs 用户录音，供自我评判
            playbackCompareBar

            Text("系统按识别文本匹配，不等同于专业发音评分。")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background((viewModel.isCorrect == true ? Color.green : Color.orange).opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    /// 标准读音 / 我的录音 双按钮回放，便于逐词对比评判
    private var playbackCompareBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Button {
                    recognizer.stopRecordingPlayback()
                    speech.speakWord(viewModel.currentWord.spelling)
                } label: {
                    Label("标准读音", systemImage: "speaker.wave.2.fill")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(.blue)

                Button {
                    speech.stop()
                    recognizer.playRecording()
                } label: {
                    Label(recognizer.isPlayingRecording ? "播放中…" : "我的录音",
                          systemImage: recognizer.isPlayingRecording ? "waveform" : "mic.fill")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(recognizer.recordedAudioURL == nil ? .gray : .green)
                .disabled(recognizer.recordedAudioURL == nil)
            }
            Text("先听标准读音，再听自己的录音，对比后决定是否需要重读。")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 6)
    }

    private var resultActions: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Button {
                    retry()
                } label: {
                    Label("再试一次", systemImage: "arrow.counterclockwise")
                        .font(.subheadline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                Button {
                    viewModel.markCorrect()
                } label: {
                    Label("我读对了", systemImage: "hand.thumbsup.fill")
                        .font(.subheadline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(viewModel.isCorrect == true)
            }

            HStack(spacing: 12) {
                Button {
                    showAnswer.toggle()
                } label: {
                    Label(showAnswer ? "隐藏拼写" : "查看拼写",
                          systemImage: showAnswer ? "eye.slash" : "eye")
                        .font(.caption)
                }
                .buttonStyle(.borderless)

                Button {
                    showExample.toggle()
                } label: {
                    Label(showExample ? "隐藏例句" : "查看例句", systemImage: "doc.text")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
            }

            Button {
                finishCurrentAndAdvance()
            } label: {
                Label(viewModel.isLast ? "完成" : "下一题",
                      systemImage: viewModel.isLast ? "checkmark.circle.fill" : "arrow.right.circle.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
    }

    // MARK: - 逻辑

    private func startRecording() {
        speech.stop()
        recognizer.clearRecording()
        recognizer.requestPermission { granted in
            guard granted else { return }
            self.recognizer.start { text in
                self.viewModel.submit(text)
                self.showAnswer = false
            }
        }
    }

    private func retry() {
        recognizer.cancel()
        recognizer.clearError()
        recognizer.clearRecording()
        speech.stop()
        viewModel.retry()
        showAnswer = false
        showExample = false
    }

    private func scheduleAutoAdvance() {
        autoAdvanceWork?.cancel()
        let work = DispatchWorkItem {
            self.autoAdvanceWork = nil
            self.finishCurrentAndAdvance()
        }
        autoAdvanceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: work)
    }

    private func finishCurrentAndAdvance() {
        autoAdvanceWork?.cancel()
        autoAdvanceWork = nil
        trainingProgress.completeCurrentWord(book: book, mode: .pronunciation)
        if viewModel.isLast {
            showResult = true
        } else {
            advance()
        }
    }

    private func advance() {
        recognizer.cancel()
        recognizer.clearError()
        recognizer.clearRecording()
        speech.stop()
        viewModel.next()
        showAnswer = false
        showExample = false
    }
}

// MARK: - ViewModel

@MainActor
final class PronunciationViewModel: ObservableObject {

    let words: [Word]

    @Published private(set) var currentIndex = 0
    @Published private(set) var recognizedText = ""
    @Published private(set) var isCorrect: Bool?
    @Published private(set) var hasAttempted = false
    @Published private(set) var correctCount = 0

    private var results: [Bool?]

    init(words: [Word]) {
        self.words = words
        self.results = Array(repeating: nil, count: words.count)
    }

    var total: Int { words.count }
    var isLast: Bool { currentIndex >= total - 1 }

    var currentWord: Word {
        guard !words.isEmpty else { return Word(spelling: "", meaning: "") }
        return words[min(max(currentIndex, 0), words.count - 1)]
    }

    func submit(_ rawText: String) {
        guard total > 0, !hasAttempted else { return }
        let cleaned = normalize(rawText)
        let correct = matches(cleaned)
        results[currentIndex] = correct
        if correct { correctCount += 1 }
        recognizedText = rawText
        isCorrect = correct
        hasAttempted = true
    }

    func retry() {
        guard total > 0 else { return }
        if results[currentIndex] == true { correctCount -= 1 }
        results[currentIndex] = nil
        recognizedText = ""
        isCorrect = nil
        hasAttempted = false
    }

    func markCorrect() {
        guard total > 0, hasAttempted else { return }
        if results[currentIndex] != true { correctCount += 1 }
        results[currentIndex] = true
        isCorrect = true
    }

    func next() {
        guard currentIndex < total - 1 else { return }
        currentIndex += 1
        recognizedText = ""
        isCorrect = nil
        hasAttempted = false
    }

    private func normalize(_ text: String) -> String {
        var value = text.lowercased()
        for prefix in ["the ", "a ", "an "] {
            if value.hasPrefix(prefix) {
                value.removeFirst(prefix.count)
                break
            }
        }
        return String(value.filter { $0.isLetter || $0.isWhitespace })
    }

    private func matches(_ text: String) -> Bool {
        let target = currentWord.spelling.lowercased()
        if text == target { return true }
        // 容忍 "it is apple" 这类识别结果中的独立目标词
        if text.split(whereSeparator: { $0.isWhitespace }).contains(Substring(target)) {
            return true
        }
        return AnswerChecker.default.check(userAnswer: text, correctSpelling: target)
    }
}

// MARK: - 结果页

struct PronunciationResultView: View {

    let total: Int
    let correctCount: Int
    @Environment(\.dismiss) private var dismiss

    private var accuracy: Int {
        total == 0 ? 0 : Int((Double(correctCount) / Double(total) * 100).rounded())
    }

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 64))
                .foregroundStyle(.green)
            Text("跟读完成")
                .font(.title.bold())
            Text("\(correctCount) / \(total)")
                .font(.system(size: 44, weight: .bold))
                .foregroundStyle(.blue)
            Text("匹配率 \(accuracy)%")
                .font(.headline)
                .foregroundStyle(.secondary)
            Text("识别文本匹配仅供参考。同音词、口音或系统识别误差可能造成误判。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button {
                dismiss()
            } label: {
                Text("完成")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(32)
        .navigationTitle("跟读结果")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }
}
