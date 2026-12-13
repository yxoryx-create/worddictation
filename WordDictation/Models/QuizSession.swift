import Foundation

/// 单题作答记录
struct QuizItem: Codable, Identifiable, Hashable {
    let id: UUID
    let word: Word
    var userAnswer: String       // 用户作答（手写识别结果或键盘输入）
    var isCorrect: Bool?       // nil = 未作答，false = 答错，true = 答对
    var durationSeconds: Double
    var inputMode: InputMode     // 输入方式

    enum InputMode: String, Codable, Hashable {
        case keyboard   = "keyboard"        // 键盘输入英文拼写
        case handwriting = "handwriting"    // 手写识别英文拼写
        case multipleChoice = "multiple_choice" // 出英文，选中文意思
    }
}

/// 一次完整的听写会话
struct QuizSession: Codable, Identifiable, Hashable {
    let id: UUID
    let bookId: UUID
    let bookName: String
    let level: String
    var items: [QuizItem]
    var startedAt: Date
    var finishedAt: Date?
    var inputMode: QuizItem.InputMode
    var speakMode: SpeakMode

    /// 朗读模式
    enum SpeakMode: String, Codable, CaseIterable, Identifiable, Hashable {
        case wordOnly     = "word_only"      // 只读单词
        case wordAndMeaning = "word_meaning" // 单词 + 中文释义
        case wordAndExample = "word_example" // 单词 + 例句
        case all          = "all"            // 单词 + 词义 + 例句

        var displayName: String {
            switch self {
            case .wordOnly:      return "仅单词"
            case .wordAndMeaning: return "单词+词义"
            case .wordAndExample: return "单词+例句"
            case .all:           return "单词+词义+例句"
            }
        }
        var id: String { rawValue }
    }

    init(bookId: UUID,
         bookName: String,
         level: String,
         words: [Word],
         inputMode: QuizItem.InputMode,
         speakMode: SpeakMode) {
        self.id = UUID()
        self.bookId = bookId
        self.bookName = bookName
        self.level = level
        self.items = words.map { QuizItem(id: UUID(),
                                          word: $0,
                                          userAnswer: "",
                                          isCorrect: nil,
                                          durationSeconds: 0,
                                          inputMode: inputMode) }
        self.startedAt = Date()
        self.finishedAt = nil
        self.inputMode = inputMode
        self.speakMode = speakMode
    }
}

extension QuizSession {
    /// 总题数
    var total: Int { items.count }

    /// 已作答数（含正确和错误）
    var answered: Int { items.filter { !$0.userAnswer.isEmpty }.count }

    /// 正确数
    var correctCount: Int { items.filter { $0.isCorrect == true }.count }

    /// 准确率 0~1
    var accuracy: Double {
        total == 0 ? 0 : Double(correctCount) / Double(total)
    }

    /// 错题列表
    var wrongItems: [QuizItem] { items.filter { $0.isCorrect == false && !$0.userAnswer.isEmpty } }

    /// 是否已结束
    var isFinished: Bool { finishedAt != nil }
}
