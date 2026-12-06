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

    var inputMode: QuizItem.InputMode {
        get { QuizItem.InputMode(rawValue: defaultInputMode) ?? .handwriting }
        set { defaultInputMode = newValue.rawValue }
    }

    /// 供 Picker 绑定的计算属性 Binding（计算属性无法用 $ 自动生成）
    var inputModeBinding: Binding<QuizItem.InputMode> {
        Binding(
            get: { self.inputMode },
            set: { self.inputMode = $0 }
        )
    }

    private init() {}
}
