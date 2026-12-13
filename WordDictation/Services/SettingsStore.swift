import Foundation
import SwiftUI

/// 全局设置持久化（用户可调项）
///
/// 目前仅存“每日新词数”：每天听写 = 该数量新词 + 遗忘曲线到期复习词。
/// 用 UserDefaults 存储，单例注入环境，改动即时生效。
final class SettingsStore: ObservableObject {

    static let shared = SettingsStore()

    /// 每日新词数量（默认 30，范围 1...200）
    @AppStorage("dailyNewWordCount") var dailyNewWordCount: Int = 30

    /// 听写默认输入方式（默认手写）
    @AppStorage("defaultInputMode") var defaultInputMode: String = QuizItem.InputMode.handwriting.rawValue

    /// 最近选择的词库 ID（UUID 字符串），跨模块、跨启动保持
    @AppStorage("selectedBookID") var selectedBookID: String = ""

    /// 听写朗读内容（单词 / 单词+词义 / 单词+例句 / 全部）
    @AppStorage("dictationSpeakMode") var dictationSpeakMode: String = QuizSession.SpeakMode.wordOnly.rawValue
    /// 听写范围选择
    @AppStorage("dictationRangeMode") var dictationRangeMode: String = "每日计划"
    /// 听写随机抽取词数 / 指定范围
    @AppStorage("dictationRandomCount") var dictationRandomCount: Int = 10
    @AppStorage("dictationRangeStart") var dictationRangeStart: Int = 1
    @AppStorage("dictationRangeEnd") var dictationRangeEnd: Int = 20

    /// 幻灯片单词字号（默认 64，可在幻灯片设置页调节）
    @AppStorage("slideshowWordFontSize") var slideshowWordFontSize: Double = 64
    /// 幻灯片显示内容与播放设置（进入时不重置）
    @AppStorage("slideshowShowWord") var slideshowShowWord: Bool = true
    @AppStorage("slideshowShowPhonetic") var slideshowShowPhonetic: Bool = true
    @AppStorage("slideshowShowMeaning") var slideshowShowMeaning: Bool = true
    @AppStorage("slideshowShowExample") var slideshowShowExample: Bool = true
    @AppStorage("slideshowSpeakEnabled") var slideshowSpeakEnabled: Bool = true
    @AppStorage("slideshowAutoPlay") var slideshowAutoPlay: Bool = true
    @AppStorage("slideshowIntervalSeconds") var slideshowIntervalSeconds: Int = 5

    var inputMode: QuizItem.InputMode {
        get { QuizItem.InputMode(rawValue: defaultInputMode) ?? .handwriting }
        set { defaultInputMode = newValue.rawValue }
    }

    var speakMode: QuizSession.SpeakMode {
        get { QuizSession.SpeakMode(rawValue: dictationSpeakMode) ?? .wordOnly }
        set { dictationSpeakMode = newValue.rawValue }
    }

    /// 供 Picker 绑定的计算属性 Binding（计算属性无法用 $ 自动生成）
    var inputModeBinding: Binding<QuizItem.InputMode> {
        Binding(
            get: { self.inputMode },
            set: { self.inputMode = $0 }
        )
    }

    var speakModeBinding: Binding<QuizSession.SpeakMode> {
        Binding(
            get: { self.speakMode },
            set: { self.speakMode = $0 }
        )
    }

    var dictationRangeModeBinding: Binding<String> {
        Binding(
            get: { self.dictationRangeMode },
            set: { self.dictationRangeMode = $0 }
        )
    }

    /// 从持久化 ID 恢复选中词库；ID 失效（词库被删）时回退到第一个
    func resolvedBookID(in books: [WordBook]) -> UUID? {
        if let id = UUID(uuidString: selectedBookID),
           books.contains(where: { $0.id == id }) {
            return id
        }
        return books.first?.id
    }

    /// 记住用户当前选择的词库
    func rememberBook(_ book: WordBook) {
        selectedBookID = book.id.uuidString
    }

    private init() {}
}
