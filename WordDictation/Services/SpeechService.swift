import Foundation
import AVFoundation

/// 语音朗读服务：封装 AVSpeechSynthesizer
///
/// 功能：
/// - 朗读单词、中文释义、英文例句
/// - 切换英式 / 美式发音（en-GB / en-US）
/// - 调节语速（0.1 ~ 1.0，默认 0.5）
/// - 重复朗读、停止
/// - 同步顺序朗读多段（单词 → 中文 → 例句）
final class SpeechService: NSObject, ObservableObject {

    static let shared = SpeechService()

    /// 当前是否正在朗读
    @Published private(set) var isSpeaking: Bool = false

    /// 语速（0.1 ~ 1.0，AVFoundation 默认 0.5）
    @Published var rate: Float = AVSpeechUtteranceDefaultSpeechRate

    /// 发音区域
    enum Accent: String, CaseIterable, Identifiable {
        case american = "en-US"
        case british = "en-GB"
        var displayName: String {
            switch self {
            case .american: return "美式"
            case .british:  return "英式"
            }
        }
        var id: String { rawValue }
    }
    @Published var accent: Accent = .american

    private let synthesizer = AVSpeechSynthesizer()

    override init() {
        super.init()
        synthesizer.delegate = self
        configureAudioSession()
    }

    // MARK: - Audio Session

    /// 配置音频会话：朗读时不静音其他音乐，App 进入后台仍可短暂播放
    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback,
                                    mode: .spokenAudio,
                                    options: [.duckOthers, .mixWithOthers])
            try session.setActive(true, options: [])
        } catch {
            // 配置失败不致命，最坏情况是朗读声音受系统静音控制
            print("[SpeechService] audio session 配置失败: \(error.localizedDescription)")
        }
    }

    // MARK: - Public API

    /// 朗读单个单词
    func speakWord(_ spelling: String) {
        speak(spelling, lang: accent.rawValue)
    }

    /// 朗读英文例句
    func speakExample(_ example: String) {
        speak(example, lang: accent.rawValue)
    }

    /// 朗读中文释义（用中文语音引擎）
    func speakMeaning(_ meaning: String) {
        speak(meaning, lang: "zh-CN")
    }

    /// 按模式朗读：
    /// - wordOnly：仅单词
    /// - wordAndMeaning：单词 + 中文释义
    /// - wordAndExample：单词 + 例句
    /// - all：单词 + 中文释义 + 例句
    func speakByMode(word: Word, mode: QuizSession.SpeakMode) {
        stop()
        configureAudioSession()

        let utterances: [AVSpeechUtterance]
        switch mode {
        case .wordOnly:
            utterances = [make(word.spelling, lang: accent.rawValue)]
        case .wordAndMeaning:
            utterances = [make(word.spelling, lang: accent.rawValue),
                          make(word.meaning, lang: "zh-CN")]
        case .wordAndExample:
            utterances = [make(word.spelling, lang: accent.rawValue),
                          make(word.example, lang: accent.rawValue)]
        case .all:
            var items = [make(word.spelling, lang: accent.rawValue)]
            if !word.meaning.isEmpty { items.append(make(word.meaning, lang: "zh-CN")) }
            if !word.example.isEmpty { items.append(make(word.example, lang: accent.rawValue)) }
            utterances = items
        }

        for (i, u) in utterances.enumerated() {
            if i == 0 {
                // 第一段立即朗读
                synthesizer.speak(u)
            } else {
                // 后续排队
                u.preUtteranceDelay = 0.4
                synthesizer.speak(u)
            }
        }
    }

    /// 停止当前朗读
    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        isSpeaking = false
    }

    // MARK: - Private

    private func speak(_ text: String, lang: String) {
        stop()
        // 跟读录音可能把 AVAudioSession 切到 record；朗读前必须恢复 playback。
        configureAudioSession()
        let u = make(text, lang: lang)
        synthesizer.speak(u)
    }

    private func make(_ text: String, lang: String) -> AVSpeechUtterance {
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: lang)
        u.rate = rate
        u.pitchMultiplier = 1.0
        u.volume = 1.0
        return u
    }
}

// MARK: - Delegate

extension SpeechService: AVSpeechSynthesizerDelegate {
    func speechSynthesizer(_ s: AVSpeechSynthesizer,
                           didStart utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { self.isSpeaking = true }
    }

    func speechSynthesizer(_ s: AVSpeechSynthesizer,
                           didFinish utterance: AVSpeechUtterance) {
        // 队列里可能还有后续 utterance，这里只在全部完成时置 false
        DispatchQueue.main.async {
            if !s.isSpeaking {
                self.isSpeaking = false
            }
        }
    }

    func speechSynthesizer(_ s: AVSpeechSynthesizer,
                           didCancel utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { self.isSpeaking = false }
    }
}
