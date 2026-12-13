import SwiftUI

/// 听写主界面：朗读 → 输入 → 判断 → 下一题
///
/// 横屏与竖屏保持一致的纵向排版（题目 → 朗读 → 输入 → 反馈 → 操作），
/// 横屏通过压缩间距/字号、答完后隐藏输入区来适配有限高度。
/// 支持三种输入：键盘、手写（停笔自动识别提交）、选择题。
struct DictationView: View {

    @EnvironmentObject var speech: SpeechService
    @EnvironmentObject var historyStore: HistoryStore
    @EnvironmentObject var trainingProgress: TrainingProgressStore
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var flow: DictationFlowController
    @Environment(\.dismiss) private var dismiss

    let book: WordBook
    let inputMode: QuizItem.InputMode
    let speakMode: QuizSession.SpeakMode
    let tracksPlan: Bool
    /// 会话续接标识：相同配置共用一份进行中的会话，退出后从原位置恢复
    let sessionKey: String?
    /// 是否从持久化会话恢复（恢复时不再用训练计划的提示额度覆盖）
    let didRestore: Bool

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
    /// 本轮已结束/已重开，onDisappear 不应再把旧会话写回存档
    @State private var sessionArchived = false
    /// 答错后是否展开正确答案（默认折叠，先给重答机会）
    @State private var showAnswer = false

    init(book: WordBook,
         words: [Word],
         inputMode: QuizItem.InputMode,
         speakMode: QuizSession.SpeakMode,
         tracksPlan: Bool = true,
         sessionKey: String? = nil) {
        self.book = book
        self.inputMode = inputMode
        self.speakMode = speakMode
        self.tracksPlan = tracksPlan
        self.sessionKey = sessionKey

        // 有匹配的未完成会话则整份恢复（位置 + 每题作答 + 提示次数）
        let restored = sessionKey.flatMap { ActiveSessionStore.shared.resume(key: $0) }
        self.didRestore = restored != nil
        if let restored {
            let vm = DictationViewModel(session: restored.session)
            vm.currentIndex = restored.index
            vm.hintUsed = restored.hintUsed
            _vm = StateObject(wrappedValue: vm)
        } else {
            let session = QuizSession(bookId: book.id,
                                      bookName: book.name,
                                      level: book.level.rawValue,
                                      words: words,
                                      inputMode: inputMode,
                                      speakMode: speakMode)
            _vm = StateObject(wrappedValue: DictationViewModel(session: session))
        }
    }

    var body: some View {
        GeometryReader { geo in
            // 横屏只是更紧凑，排版顺序与竖屏完全一致
            let compact = geo.size.width > geo.size.height
            VStack(spacing: 0) {
                progressBar(compact: compact)
                if inputMode == .handwriting {
                    // 手写不进 ScrollView：外层滚动手势会吞掉手指触摸
                    portraitContent(compact: compact,
                                    canvasHeight: compact ? max(90, geo.size.height - 300) : 240)
                } else {
                    ScrollView {
                        portraitContent(compact: compact, canvasHeight: 240)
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
        .onAppear {
            let shouldTrack = tracksPlan
            let currentBook = book
            let progressStore = trainingProgress
            vm.onCommitted = { _ in
                guard shouldTrack else { return }
                progressStore.completeCurrentWord(book: currentBook, mode: .dictation)
            }
            // 新建会话才训练计划里的提示额度；整份会话恢复时它已随 session 存好，不要覆盖
            if shouldTrack && !didRestore {
                vm.hintUsed = progressStore.hintUsed(mode: .dictation)
            }
            vm.onHintUsageChanged = { used in
                if shouldTrack { progressStore.setHintUsed(used, mode: .dictation) }
                persistSession()
            }
            generateChoices()
            speakCurrent()
            // 首次进入即建立会话存档，之后每步推进/退出都会更新
            if sessionKey != nil { persistSession() }
        }
        .onDisappear {
            speech.stop()
            autoAdvanceWork?.cancel()
            autoAdvanceWork = nil
            // 退出不丢弃进度：整份会话写盘，下次同配置进入从原位置继续
            persistSession()
        }
        .navigationDestination(isPresented: $showResult) {
            ResultView(session: vm.session)
        }
    }

    @ViewBuilder
    private func portraitContent(compact: Bool, canvasHeight: CGFloat) -> some View {
        VStack(spacing: compact ? 6 : 20) {
            questionHeader(compact: compact)
            playButton(compact: compact)
            // 横屏且本题已作答：隐藏输入区，把空间让给反馈与操作按钮，避免溢出被裁
            if !(compact && vm.currentItem.isCorrect != nil) {
                inputArea(compact: compact, canvasHeight: canvasHeight)
            }
            feedbackArea(compact: compact)
            actionButtons
        }
        .padding(compact ? 8 : 16)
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

    // MARK: - 词库位置

    /// 当前单词在原词库中的位置（1 起）。三种输入方式定稿后统一展示，
    /// 便于用户回到词库快速定位这个词；找不到（临时词库/异常）时显示占位。
    private var currentWordPositionText: String {
        let total = book.words.count
        guard total > 0 else { return "" }
        let word = vm.currentWord
        let idx = book.words.firstIndex { $0.id == word.id }
            ?? book.words.firstIndex { $0.spelling == word.spelling }
        if let idx = idx {
            return "词库位置：第 \(idx + 1) / \(total) 词"
        }
        return "词库位置：— / \(total) 词"
    }

    // MARK: - 题目头部（默认隐藏词义，仅在提示或答错后展示）

    private func questionHeader(compact: Bool) -> some View {
        VStack(spacing: compact ? 4 : 8) {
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
        .padding(compact ? 8 : 16)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 朗读按钮

    private func playButton(compact: Bool) -> some View {
        HStack(spacing: compact ? 10 : 16) {
            Button {
                speakCurrent()
            } label: {
                Label(speech.isSpeaking ? "朗读中…" : "朗读",
                      systemImage: speech.isSpeaking ? "speaker.wave.2.bubble" : "play.circle.fill")
                    .font(compact ? .subheadline : .title3)
            }
            .buttonStyle(.borderedProminent)

            Button {
                speech.speakWord(vm.currentWord.spelling)
            } label: {
                Label("仅单词", systemImage: "1.circle")
                    .font(compact ? .caption : .subheadline)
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
        VStack(spacing: compact ? 6 : 12) {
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

    @ViewBuilder
    private func feedbackArea(compact: Bool) -> some View {
        if let correct = vm.currentItem.isCorrect {
            VStack(spacing: compact ? 6 : 8) {
                    // 提交最终答案后显示该词在原词库中的位置（键盘/手写/选择通用）
                    Text(currentWordPositionText)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.blue)
                    if correct {
                        Label("正确！", systemImage: "checkmark.seal.fill")
                            .font(compact ? .title3.bold() : .title2.bold())
                            .foregroundStyle(.green)
                        // 答对后展示原始词与用户作答，便于核对，约 1 秒后自动进入下一词
                        VStack(spacing: 2) {
                            Text("单词：\(vm.currentWord.spelling)")
                                .font(compact ? .subheadline.weight(.semibold) : .body.weight(.semibold))
                            Text("你的作答：\(vm.currentItem.userAnswer)")
                                .font(compact ? .caption : .subheadline)
                                .foregroundStyle(.secondary)
                        }
                        if let next = ReviewStore.shared.nextText(for: vm.currentWord) {
                            Text(next)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    } else {
                        // 答错：默认不显示正确答案，但始终展示用户实际作答（键盘/手写/选择）
                        VStack(spacing: compact ? 4 : 6) {
                            Label("错误", systemImage: "xmark.seal.fill")
                                .font(compact ? .title3.bold() : .title2.bold())
                                .foregroundStyle(.red)
                            Text("你的作答：\(vm.currentItem.userAnswer.isEmpty ? "（未作答）" : vm.currentItem.userAnswer)")
                                .font(compact ? .caption : .subheadline)
                                .foregroundStyle(.secondary)

                            if showAnswer {
                                VStack(spacing: 2) {
                                    Text("正确答案：\(vm.currentWord.spelling)")
                                        .font(.body.weight(.semibold))
                                    if !vm.currentWord.phonetic.isEmpty {
                                        Text(vm.currentWord.phonetic)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            } else {
                                Text("写错了，可以再试一次")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            HStack(spacing: 12) {
                                Button {
                                    retry()
                                } label: {
                                    Label("重答", systemImage: "arrow.counterclockwise")
                                        .font(.subheadline)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(.orange)

                                Button {
                                    revealAnswer()
                                } label: {
                                    Label(showAnswer ? "已显示答案" : "查看答案",
                                          systemImage: "eye")
                                        .font(.subheadline)
                                }
                                .buttonStyle(.bordered)
                                .disabled(showAnswer || vm.hintRemaining <= 0)
                            }

                            Text("提示剩余 \(vm.hintRemaining) / \(DictationViewModel.hintLimit) 次（本轮）")
                                .font(.caption2)
                                .foregroundStyle(vm.hintRemaining > 0 ? Color.secondary : Color.orange)

                            if vm.hintRemaining <= 0 {
                                Button {
                                    restartRound()
                                } label: {
                                    Label("提示已用完，重新开始本轮", systemImage: "arrow.counterclockwise")
                                        .font(.caption)
                                }
                                .buttonStyle(.bordered)
                                .tint(.orange)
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
                .padding(compact ? 8 : 16)
                .frame(maxWidth: .infinity)
                .background(correct ? Color.green.opacity(0.1) : Color.red.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            } else {
                VStack(spacing: compact ? 6 : 10) {
                    HStack(spacing: compact ? 12 : 16) {
                        Button {
                            vm.useHint()
                        } label: {
                            Label(vm.showHint ? "隐藏释义" : "提示释义",
                                  systemImage: vm.showHint ? "eye.slash" : "lightbulb")
                                .font(compact ? .caption2 : .caption)
                        }
                        .buttonStyle(.borderless)
                        .disabled(!vm.showHint && vm.hintRemaining <= 0)

                        Button {
                            vm.useExample()
                        } label: {
                            Label(vm.showExample ? "隐藏例句" : "查看例句",
                                  systemImage: vm.showExample ? "eye.slash" : "doc.text")
                                .font(compact ? .caption2 : .caption)
                        }
                        .buttonStyle(.borderless)
                        .disabled(!vm.showExample && vm.hintRemaining <= 0)
                    }

                    Text("提示剩余 \(vm.hintRemaining) / \(DictationViewModel.hintLimit) 次（本轮）")
                        .font(.caption2)
                        .foregroundStyle(vm.hintRemaining > 0 ? Color.secondary : Color.orange)

                    if vm.hintRemaining <= 0 {
                        Button {
                            restartRound()
                        } label: {
                            Label("提示已用完，重新开始本轮", systemImage: "arrow.counterclockwise")
                                .font(.caption)
                        }
                        .buttonStyle(.bordered)
                        .tint(.orange)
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
                if vm.isFinished { finish() } else { generateChoices(); speakCurrent(); persistSession() }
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

    /// 把当前整份会话（位置 + 每题作答 + 提示次数）写入磁盘，供退出后续接
    private func persistSession() {
        guard let key = sessionKey, !sessionArchived else { return }
        ActiveSessionStore.shared.save(session: vm.session,
                                       index: vm.currentIndex,
                                       hintUsed: vm.hintUsed,
                                       key: key)
    }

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

    /// 答对后短暂停留展示反馈，再自动进入下一题；答错则停留供重答/查看答案
    private func scheduleAutoAdvanceIfCorrect() {
        guard vm.currentItem.isCorrect == true, !vm.isFinished else { return }
        autoAdvanceWork?.cancel()
        let work = DispatchWorkItem {
            self.autoAdvanceWork = nil
            self.nextOrFinish()
        }
        autoAdvanceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: work)
    }

    /// 提示次数用完后的重新开始：
    /// - 属于训练计划：整组（如 30 词）从头开始，提示额度恢复 3 次
    /// - 非计划（错题重练 / 全词库随机）：只重开当前这组
    private func restartRound() {
        autoAdvanceWork?.cancel()
        autoAdvanceWork = nil
        if let key = sessionKey { ActiveSessionStore.shared.clear(key: key) }
        if tracksPlan {
            // 即将被新会话替换，阻止本视图 onDisappear 写回旧状态
            sessionArchived = true
            trainingProgress.restartCurrentGroup(mode: .dictation)
            let reviewPool = ReviewStore.shared.allKnownWords
            let plan = ReviewStore.shared.dailyPlan(
                newWordsFrom: book.words,
                reviewPool: reviewPool,
                newCount: settings.dailyNewWordCount
            )
            let words = trainingProgress.nextGroup(from: book,
                                                   mode: .dictation,
                                                   count: max(1, settings.dailyNewWordCount),
                                                   plannedWords: plan,
                                                   wordPool: reviewPool.isEmpty ? book.words : reviewPool)
            guard !words.isEmpty else { return }
            flow.start(book: book,
                       words: words,
                       inputMode: inputMode,
                       speakMode: speakMode,
                       tracksPlan: true,
                       sessionKey: sessionKey)
        } else {
            sessionArchived = false
            vm.restartRound()
            resetInput()
            generateChoices()
            speakCurrent()
            persistSession()
        }
    }

    /// 答错后查看答案：与提示释义/例句共用本轮 3 次额度，不能无限使用
    private func revealAnswer() {
        guard vm.consumeHint() else { return }
        showAnswer = true
    }

    /// 答错后重新作答：清空本题状态与输入，画板解锁，答案重新折叠
    private func retry() {
        autoAdvanceWork?.cancel()
        autoAdvanceWork = nil
        vm.retryCurrent()
        showAnswer = false
        resetInput()
    }

    private func resetInput() {
        autoAdvanceWork?.cancel()
        autoAdvanceWork = nil
        vm.keyboardAnswer = ""
        recognizedText = ""
        candidates = []
        isRecognizing = false
        selectedChoice = nil
        showAnswer = false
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
            persistSession()
        }
    }

    private func finish() {
        vm.finish()
        historyStore.save(vm.session)
        // 本轮已完成：清掉续接存档，下次进入是全新一轮
        sessionArchived = true
        if let key = sessionKey { ActiveSessionStore.shared.clear(key: key) }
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
    /// 本轮提示（释义 + 例句）已用次数
    @Published var hintUsed: Int = 0

    /// 每轮提示（释义 + 例句合计）最多使用次数
    static let hintLimit = 3
    var hintRemaining: Int { max(0, DictationViewModel.hintLimit - hintUsed) }

    private let checker = AnswerChecker.default

    /// 本题定稿后通知外部推进训练计划
    var onCommitted: ((Word) -> Void)?
    /// 提示额度变化时通知外部持久化（跟随训练计划的整组词）
    var onHintUsageChanged: ((Int) -> Void)?

    /// 已把作答结果写入遗忘曲线的题目索引，避免重复写入
    private var committed = Set<Int>()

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
        // 复习记录延后到本题定稿时写入：重答只需清空作答状态，不会污染遗忘曲线
        if !correct { showHint = true }
    }

    /// 撤销本题作答，允许重新输入；此时复习记录尚未写入，无需回滚
    func retryCurrent() {
        guard currentIndex < session.items.count else { return }
        session.items[currentIndex].userAnswer = ""
        session.items[currentIndex].isCorrect = nil
        showHint = false
        showExample = false
        lastError = nil
        keyboardAnswer = ""
    }

    /// 本题定稿（下一题 / 跳过 / 完成）时写入遗忘曲线，每题只写一次
    func commitCurrent() {
        guard currentIndex < session.items.count,
              !committed.contains(currentIndex) else { return }
        guard let correct = session.items[currentIndex].isCorrect else { return }
        ReviewStore.shared.record(word: currentWord, correct: correct)
        committed.insert(currentIndex)
        onCommitted?(currentWord)
    }

    func skipCurrent() {
        guard currentIndex < session.items.count else { return }
        if session.items[currentIndex].isCorrect == nil {
            session.items[currentIndex].userAnswer = ""
            session.items[currentIndex].isCorrect = false
        }
        advance()
    }

    func next() {
        advance()
    }

    func finish() {
        commitCurrent()
        session.finishedAt = Date()
    }

    /// 答对后查看释义不消耗次数（答案已揭晓，仅作复习）
    func toggleHint() {
        showHint.toggle()
    }

    /// 统一消耗一次提示额度（释义 / 例句 / 答错后查看答案共用 3 次额度）
    @discardableResult
    func consumeHint() -> Bool {
        guard hintRemaining > 0 else { return false }
        hintUsed += 1
        onHintUsageChanged?(hintUsed)
        return true
    }

    /// 未作答时点「提示释义」消耗一次；已展开时收起不消耗
    func useHint() {
        if showHint {
            showHint = false
        } else if consumeHint() {
            showHint = true
        }
    }

    /// 未作答时点「查看例句」消耗一次；已展开时收起不消耗
    func useExample() {
        if showExample {
            showExample = false
        } else if consumeHint() {
            showExample = true
        }
    }

    /// 重新开始本轮：清空全部作答状态并重置提示次数，保留复习记录避免重复写入
    func restartRound() {
        guard total > 0 else { return }
        for i in session.items.indices {
            session.items[i].userAnswer = ""
            session.items[i].isCorrect = nil
        }
        currentIndex = 0
        keyboardAnswer = ""
        showHint = false
        showExample = false
        lastError = nil
        hintUsed = 0
    }

    private func advance() {
        commitCurrent()
        if currentIndex + 1 < session.items.count {
            currentIndex += 1
            keyboardAnswer = ""
            showHint = false
            showExample = false
            lastError = nil
        }
    }
}

/// 进行中的听写会话持久化。
/// 按 sessionKey（词库 + 范围 + 输入/朗读配置）保存整份会话：当前位置、每题作答、提示次数。
/// 退出后再次进入同一配置时整份恢复，进度显示「第 6/30 题」而不是重开成 1/25。
final class ActiveSessionStore {
    static let shared = ActiveSessionStore()

    struct Snapshot {
        let session: QuizSession
        let index: Int
        let hintUsed: Int
    }

    private struct Stored: Codable {
        var session: QuizSession
        var index: Int
        var hintUsed: Int
    }

    private let storageKey = "activeDictationSessions.v1"
    private let defaults = UserDefaults.standard
    private var items: [String: Stored] = [:]

    private init() {
        if let data = defaults.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([String: Stored].self, from: data) {
            items = decoded
        }
    }

    func resume(key: String) -> Snapshot? {
        guard let s = items[key], s.session.finishedAt == nil, !s.session.items.isEmpty else { return nil }
        let idx = min(max(s.index, 0), s.session.items.count - 1)
        return Snapshot(session: s.session, index: idx, hintUsed: max(0, s.hintUsed))
    }

    func save(session: QuizSession, index: Int, hintUsed: Int, key: String) {
        items[key] = Stored(session: session, index: index, hintUsed: hintUsed)
        persist()
    }

    func clear(key: String) {
        items[key] = nil
        persist()
    }

    /// 清除某词库所有进行中会话（进入下一轮 / 再来一组时调用，避免旧会话残留）
    func clear(bookID: UUID) {
        let keys = items.keys.filter { items[$0]?.session.bookId == bookID }
        keys.forEach { items[$0] = nil }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(items) {
            defaults.set(data, forKey: storageKey)
        }
    }
}
