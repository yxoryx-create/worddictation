import SwiftUI

/// 听写主界面：朗读 → 输入 → 判断 → 下一题
///
/// 支持两种输入：
/// - keyboard：TextField 直接输入
/// - handwriting：自绘 UIKit 画板 + Vision OCR 识别，停笔自动识别并提交（识别逻辑在 HandwritingCanvasView 内部）
struct DictationView: View {

    @EnvironmentObject var speech: SpeechService
    @EnvironmentObject var historyStore: HistoryStore
    @Environment(\.dismiss) private var dismiss

    let book: WordBook
    let inputMode: QuizItem.InputMode
    let speakMode: QuizSession.SpeakMode

    @StateObject private var vm: DictationViewModel

    // 手写相关（由 HandwritingCanvasView 回填）
    @State private var recognizedText: String = ""
    @State private var candidates: [String] = []
    @State private var isRecognizing = false
    /// 换题时递增，驱动手绘画板清空
    @State private var canvasResetToken = 0

    // 选择题相关
    @State private var selectedChoice: String?
    @State private var choices: [String] = []

    @State private var showResult = false
    /// 答对后自动进入下一题的延时任务
    @State private var autoAdvanceWork: DispatchWorkItem?

    init(book: WordBook,
         words: [Word],
         inputMode: QuizItem.InputMode,
         speakMode: QuizSession.SpeakMode) {
        self.book = book
        self.inputMode = inputMode
        self.speakMode = speakMode
        let session = QuizSession(bookId: book.id,
                                  bookName: book.name,
                                  level: book.level.rawValue,
                                  words: words,
                                  inputMode: inputMode,
                                  speakMode: speakMode)
        _vm = StateObject(wrappedValue: DictationViewModel(session: session))
    }

    var body: some View {
        GeometryReader { geo in
            // 横屏可用高度很小：改左右分栏，左列输入、右列题目信息与按钮
            let landscape = geo.size.width > geo.size.height
            VStack(spacing: 0) {
                progressBar(compact: landscape)
                if landscape {
                    HStack(alignment: .top, spacing: 16) {
                        // 左列：输入区（手写画板不能放进 ScrollView，否则吞掉触摸）
                        VStack(spacing: 8) {
                            inputArea(compact: true,
                                      canvasHeight: max(110, geo.size.height - 170))
                        }
                        .frame(maxWidth: .infinity)

                        // 右列：题目、朗读、反馈、操作
                        VStack(spacing: 10) {
                            questionHeader
                            playButton
                            feedbackArea
                            Spacer(minLength: 0)
                            actionButtons
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .padding(12)
                } else if inputMode == .handwriting {
                    // 竖屏手写：不进 ScrollView，避免手势冲突
                    portraitContent(compact: false, canvasHeight: 240)
                } else {
                    ScrollView {
                        portraitContent(compact: false, canvasHeight: 240)
                    }
                }
            }
        }
        .navigationTitle("听写中")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button("退出") { dismiss() }
                    .foregroundStyle(.red)
            }
        }
        .onAppear { generateChoices(); speakCurrent() }
        .onDisappear {
            speech.stop()
            autoAdvanceWork?.cancel()
            autoAdvanceWork = nil
        }
        .navigationDestination(isPresented: $showResult) {
            ResultView(session: vm.session)
        }
    }

    @ViewBuilder
    private func portraitContent(compact: Bool, canvasHeight: CGFloat) -> some View {
        VStack(spacing: compact ? 10 : 20) {
            questionHeader
            playButton
            inputArea(compact: compact, canvasHeight: canvasHeight)
            feedbackArea
            actionButtons
        }
        .padding(compact ? 12 : 16)
    }

    /// 输入区：按输入方式分发（横竖屏共用）
    @ViewBuilder
    private func inputArea(compact: Bool, canvasHeight: CGFloat) -> some View {
        if inputMode == .keyboard {
            keyboardInput
        } else if inputMode == .multipleChoice {
            multipleChoiceInput
        } else {
            handwritingInput(canvasHeight: canvasHeight, compact: compact)
        }
    }

    // MARK: - 进度条

    private func progressBar(compact: Bool) -> some View {
        VStack(spacing: compact ? 2 : 4) {
            ProgressView(value: Double(vm.answered), total: Double(max(vm.total, 1)))
                .tint(.blue)
            HStack {
                Text("第 \(min(vm.currentIndex + 1, vm.total)) / \(vm.total) 题")
                    .font(.caption)
                Spacer()
                Text("已答 \(vm.answered) · 正确 \(vm.correctCount)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal)
            .padding(.bottom, compact ? 2 : 6)
        }
        .background(Color(.systemBackground))
    }

    // MARK: - 题目头部（默认隐藏词义，仅在提示或答错后展示）

    private var questionHeader: some View {
        VStack(spacing: 8) {
            if vm.showHint || vm.currentItem.isCorrect == false {
                VStack(spacing: 4) {
                    Text(vm.currentWord.partOfSpeech)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(vm.currentWord.meaning)
                        .font(.title3.bold())
                }
            } else if inputMode == .multipleChoice {
                VStack(spacing: 4) {
                    Text(vm.currentWord.spelling)
                        .font(.largeTitle.bold())
                    if !vm.currentWord.phonetic.isEmpty {
                        Text(vm.currentWord.phonetic)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Text("听单词，写出拼写")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if vm.showExample {
                Text("例句：\(vm.currentWord.example)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 朗读按钮

    private var playButton: some View {
        HStack(spacing: 16) {
            Button {
                speakCurrent()
            } label: {
                Label(speech.isSpeaking ? "朗读中…" : "朗读",
                      systemImage: speech.isSpeaking ? "speaker.wave.2.bubble" : "play.circle.fill")
                    .font(.title3)
            }
            .buttonStyle(.borderedProminent)

            Button {
                speech.speakWord(vm.currentWord.spelling)
            } label: {
                Label("仅单词", systemImage: "1.circle")
                    .font(.subheadline)
            }
            .buttonStyle(.bordered)
        }
    }

    // MARK: - 选择题输入

    private var multipleChoiceInput: some View {
        MultipleChoiceView(word: vm.currentWord,
                           choices: choices,
                           selected: selectedChoice) { text in
            submitChoice(text)
        }
    }

    // MARK: - 键盘输入

    private var keyboardInput: some View {
        VStack(spacing: 10) {
            TextField("在此输入单词", text: $vm.keyboardAnswer)
                .textFieldStyle(.roundedBorder)
                .font(.title3)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.done)
                .onSubmit { submitKeyboard() }

            Button {
                submitKeyboard()
            } label: {
                Text("提交答案")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(vm.keyboardAnswer.isEmpty || vm.currentItem.isCorrect != nil)
        }
    }

    // MARK: - 手写输入

    private func handwritingInput(canvasHeight: CGFloat, compact: Bool) -> some View {
        VStack(spacing: compact ? 8 : 12) {
            HandwritingCanvasView(
                recognizedText: $recognizedText,
                candidates: $candidates,
                isRecognizing: $isRecognizing,
                errorMessage: $vm.lastError,
                isLocked: vm.currentItem.isCorrect != nil,
                resetToken: canvasResetToken,
                canvasHeight: canvasHeight,
                compact: compact
            ) { text in
                submitHandwriting(text: text)
            }

            // 识别结果（自动提交后仍展示，便于核对）
            if !recognizedText.isEmpty {
                VStack(spacing: 6) {
                    Text("识别结果：\(recognizedText)")
                        .font(.body.weight(.medium))
                    if candidates.count > 1 {
                        Text("候选：\(candidates.prefix(5).joined(separator: " / "))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding()
                .frame(maxWidth: .infinity)
                .background(Color.yellow.opacity(0.15))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }

            if let err = vm.lastError {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    // MARK: - 反馈区

    private var feedbackArea: some View {
        Group {
            if let correct = vm.currentItem.isCorrect {
                VStack(spacing: 8) {
                    if correct {
                        Label("正确！", systemImage: "checkmark.seal.fill")
                            .font(.title2.bold())
                            .foregroundStyle(.green)
                        if let next = ReviewStore.shared.nextText(for: vm.currentWord) {
                            Text(next)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        VStack(spacing: 4) {
                            Label("错误", systemImage: "xmark.seal.fill")
                                .font(.title2.bold())
                                .foregroundStyle(.red)
                            Text("正确答案：\(vm.currentWord.spelling)")
                                .font(.body.weight(.semibold))
                            if !vm.currentWord.phonetic.isEmpty {
                                Text(vm.currentWord.phonetic)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    Button {
                        vm.toggleHint()
                    } label: {
                        Label(vm.showHint ? "隐藏释义" : "查看释义",
                              systemImage: vm.showHint ? "eye.slash" : "eye")
                            .font(.caption)
                    }
                    .buttonStyle(.borderless)
                }
                .padding()
                .frame(maxWidth: .infinity)
                .background(correct ? Color.green.opacity(0.1) : Color.red.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            } else {
                HStack(spacing: 16) {
                    Button {
                        vm.toggleHint()
                    } label: {
                        Label(vm.showHint ? "隐藏释义" : "提示释义",
                              systemImage: vm.showHint ? "eye.slash" : "lightbulb")
                            .font(.caption)
                    }
                    .buttonStyle(.borderless)

                    Button {
                        vm.showExample.toggle()
                    } label: {
                        Label(vm.showExample ? "隐藏例句" : "查看例句",
                              systemImage: vm.showExample ? "eye.slash" : "doc.text")
                            .font(.caption)
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
    }

    // MARK: - 操作按钮

    private var actionButtons: some View {
        HStack(spacing: 12) {
            Button {
                vm.skipCurrent()
                resetInput()
                if vm.isFinished { finish() } else { generateChoices(); speakCurrent() }
            } label: {
                Label("跳过", systemImage: "forward.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(vm.isFinished || vm.currentItem.isCorrect != nil)

            Button {
                nextOrFinish()
            } label: {
                Label(vm.currentIndex + 1 >= vm.total ? "完成" : "下一题",
                      systemImage: vm.currentIndex + 1 >= vm.total ? "checkmark.circle.fill" : "arrow.right.circle.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(vm.currentIndex + 1 >= vm.total ? .green : .blue)
            .disabled(vm.currentItem.isCorrect == nil)
        }
    }

    // MARK: - 逻辑

    private func speakCurrent() {
        // 选择题只朗读英文单词，避免读出中文答案
        let mode: QuizSession.SpeakMode = inputMode == .multipleChoice ? .wordOnly : speakMode
        speech.speakByMode(word: vm.currentWord, mode: mode)
    }

    /// 生成 4 个中文选项：1 个正确答案 + 3 个同词库干扰项
    private func generateChoices() {
        let correct = vm.currentWord.meaning
        guard !correct.isEmpty else { choices = []; return }

        var pool = Array(Set(book.words.map { $0.meaning }
            .filter { !$0.isEmpty && $0 != correct }))
        pool.shuffle()

        var result = [correct]
        for candidate in pool where result.count < 4 { result.append(candidate) }

        // 词库太小时用通用释义兜底
        let fallback = ["书本", "学校", "朋友", "汽车", "老虎", "快乐", "窗户", "老师", "天空", "河流"]
        for candidate in fallback where result.count < 4 && !result.contains(candidate) {
            result.append(candidate)
        }
        choices = result.shuffled()
    }

    private func submitChoice(_ text: String) {
        guard vm.currentItem.isCorrect == nil else { return }
        selectedChoice = text
        // 中文释义不走英文拼写判分，直接按是否等于标准释义判定
        vm.submit(answer: text, forcedCorrect: text == vm.currentWord.meaning)
        scheduleAutoAdvanceIfCorrect()
    }

    private func submitKeyboard() {
        guard !vm.keyboardAnswer.isEmpty else { return }
        vm.submit(answer: vm.keyboardAnswer)
        scheduleAutoAdvanceIfCorrect()
    }

    private func submitHandwriting(text: String) {
        vm.submit(answer: text)
        scheduleAutoAdvanceIfCorrect()
    }

    /// 答对后短暂停留展示反馈，再自动进入下一题；答错则停留供查看正确答案
    private func scheduleAutoAdvanceIfCorrect() {
        guard vm.currentItem.isCorrect == true, !vm.isFinished else { return }
        autoAdvanceWork?.cancel()
        let work = DispatchWorkItem {
            self.autoAdvanceWork = nil
            self.nextOrFinish()
        }
        autoAdvanceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: work)
    }

    private func resetInput() {
        autoAdvanceWork?.cancel()
        autoAdvanceWork = nil
        vm.keyboardAnswer = ""
        recognizedText = ""
        candidates = []
        isRecognizing = false
        selectedChoice = nil
        canvasResetToken += 1
    }

    private func nextOrFinish() {
        if vm.currentIndex + 1 >= vm.total {
            finish()
        } else {
            vm.next()
            resetInput()
            generateChoices()
            speakCurrent()
        }
    }

    private func finish() {
        vm.finish()
        historyStore.save(vm.session)
        showResult = true
    }
}

// MARK: - ViewModel

@MainActor
final class DictationViewModel: ObservableObject {

    @Published var session: QuizSession
    @Published var currentIndex: Int = 0
    @Published var keyboardAnswer: String = ""
    @Published var showHint: Bool = false
    @Published var showExample: Bool = false
    @Published var lastError: String?

    private let checker = AnswerChecker.default

    init(session: QuizSession) {
        self.session = session
    }

    var total: Int { session.total }
    var answered: Int { session.answered }
    var correctCount: Int { session.correctCount }
    var isFinished: Bool { session.isFinished }

    var currentItem: QuizItem {
        guard currentIndex < session.items.count else {
            return session.items.last ?? QuizItem(id: UUID(),
                                                  word: Word(spelling: "", meaning: ""),
                                                  userAnswer: "",
                                                  isCorrect: false,
                                                  durationSeconds: 0,
                                                  inputMode: .keyboard)
        }
        return session.items[currentIndex]
    }

    var currentWord: Word { currentItem.word }

    func submit(answer: String, forcedCorrect: Bool? = nil) {
        guard currentIndex < session.items.count else { return }
        guard session.items[currentIndex].isCorrect == nil else { return }

        let correct = forcedCorrect ?? checker.check(userAnswer: answer,
                                                     correctSpelling: currentWord.spelling)
        session.items[currentIndex].userAnswer = answer
        session.items[currentIndex].isCorrect = correct
        // 遗忘曲线：按作答结果安排下次复习时间
        ReviewStore.shared.record(word: currentWord, correct: correct)
        // 答错自动展示释义
        if !correct { showHint = true }
    }

    func skipCurrent() {
        guard currentIndex < session.items.count else { return }
        if session.items[currentIndex].isCorrect == nil {
            session.items[currentIndex].userAnswer = ""
            session.items[currentIndex].isCorrect = false
            ReviewStore.shared.record(word: currentWord, correct: false)
        }
        advance()
    }

    func next() {
        advance()
    }

    func finish() {
        session.finishedAt = Date()
    }

    func toggleHint() {
        showHint.toggle()
    }

    private func advance() {
        if currentIndex + 1 < session.items.count {
            currentIndex += 1
            keyboardAnswer = ""
            showHint = false
            showExample = false
            lastError = nil
        }
    }
}
