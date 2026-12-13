import Foundation
import SwiftUI

/// 训练计划续接：按“日期 + 词库 + 训练类型”保存当前组和已完成词。
/// 重新进入时从当前组未完成的位置继续；当前组完成后生成下一组。
@MainActor
final class TrainingProgressStore: ObservableObject {
    static let shared = TrainingProgressStore()

    enum Mode: String, Codable {
        case dictation, pronunciation, slideshow
    }

    private struct Progress: Codable {
        var queue: [String] = []
        var index: Int = 0
        var completed: [String] = []
        /// 本组累计使用的提示次数。退出后继续剩余词时沿用，整组结束/重开才清零。
        var hintUsed: Int = 0

        enum CodingKeys: String, CodingKey {
            case queue, index, completed, hintUsed
        }

        /// 兼容旧版本存档（没有 hintUsed 字段），不能因缺字段导致整份进度丢失
        init() {}

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            queue = try container.decodeIfPresent([String].self, forKey: .queue) ?? []
            index = try container.decodeIfPresent(Int.self, forKey: .index) ?? 0
            completed = try container.decodeIfPresent([String].self, forKey: .completed) ?? []
            hintUsed = try container.decodeIfPresent(Int.self, forKey: .hintUsed) ?? 0
        }
    }

    private struct Snapshot: Codable {
        var days: [String: [String: Progress]] = [:]
    }

    @Published private(set) var revision: Int = 0
    private var snapshot = Snapshot()
    private let defaults: UserDefaults
    private let storageKey = "trainingProgress.v1"

    private init() {
        defaults = .standard
        if let data = defaults.data(forKey: storageKey),
           let saved = try? JSONDecoder().decode(Snapshot.self, from: data) {
            snapshot = saved
        }
    }

    /// 取出当前组剩余单词；没有当前组则按计划生成下一组。
    /// - Parameters:
    ///   - book: 当前词库
    ///   - mode: 训练类型
    ///   - count: 每组最大词数
    ///   - plannedWords: 当日计划（新词 + 到期复习）
    func nextGroup(from book: WordBook,
                   mode: Mode,
                   count: Int,
                   plannedWords: [Word],
                   wordPool: [Word]? = nil) -> [Word] {
        guard count > 0, !book.words.isEmpty else { return [] }
        let day = Self.dayKey()
        // 复习词可能来自其它词库（跨词库复习），队列还原要用全局词池
        let pool = wordPool ?? book.words
        var modes = snapshot.days[day] ?? [:]
        var progress = modes[mode.rawValue] ?? Progress()
        progress.queue = progress.queue.filter { key in pool.contains { Self.key($0) == key } }
        progress.completed = Array(Set(progress.completed)).filter { key in
            pool.contains { Self.key($0) == key }
        }
        if progress.index > progress.queue.count { progress.index = 0 }

        // 当前组尚未完成：直接续接剩余部分，不从头开始。
        if progress.index < progress.queue.count {
            let remaining = Array(progress.queue[progress.index...])
            modes[mode.rawValue] = progress
            snapshot.days[day] = modes
            save()
            return remaining.compactMap { key in pool.first { Self.key($0) == key } }
        }

        let base = plannedWords.isEmpty ? book.words : plannedWords
        var completed = Set(progress.completed)
        var candidates = base.filter { !completed.contains(Self.key($0)) }

        // 当日计划已练完但词库还有词：继续下一组未练词。
        if candidates.isEmpty {
            candidates = book.words.filter { !completed.contains(Self.key($0)) }
        }
        // 词库全部完成：开始新一轮，清空当日完成记录。
        if candidates.isEmpty {
            completed.removeAll()
            progress.completed.removeAll()
            candidates = base
        }

        // 传入明确计划时（今日新词 + 到期复习），整份计划都要练；
        // count 只限制「新词数」，不能再把后面的到期复习词截断掉。
        let picked = plannedWords.isEmpty ? Array(candidates.prefix(count)) : candidates
        guard !picked.isEmpty else { return [] }
        progress.queue = picked.map(Self.key)
        progress.index = 0
        progress.hintUsed = 0
        modes[mode.rawValue] = progress
        snapshot.days[day] = modes
        save()
        return picked
    }

    /// 取出当前组的完整词表与已完成位置（供幻灯片这类需要显示「101/200」的界面使用）。
    /// 返回 words 是整组，startIndex 是已完成数；界面从第 startIndex 个词继续。
    func currentGroup(from book: WordBook,
                      mode: Mode,
                      count: Int,
                      plannedWords: [Word],
                      wordPool: [Word]? = nil) -> (words: [Word], startIndex: Int) {
        _ = nextGroup(from: book, mode: mode, count: count,
                      plannedWords: plannedWords, wordPool: wordPool)
        guard let progress = snapshot.days[Self.dayKey()]?[mode.rawValue],
              !progress.queue.isEmpty else { return ([], 0) }
        let pool = wordPool ?? book.words
        let words = progress.queue.compactMap { key in
            pool.first { Self.key($0) == key }
        }
        return (words, min(progress.index, words.count))
    }

    /// 当前词完成：推进到组内下一词；组尾自动清空，下次进入生成新组。
    func completeCurrentWord(book: WordBook, mode: Mode) {
        let day = Self.dayKey()
        guard var modes = snapshot.days[day], var progress = modes[mode.rawValue],
              progress.index < progress.queue.count else { return }
        let key = progress.queue[progress.index]
        if !progress.completed.contains(key) { progress.completed.append(key) }
        progress.index += 1
        if progress.index >= progress.queue.count {
            progress.queue = []
            progress.index = 0
            progress.hintUsed = 0
        }
        modes[mode.rawValue] = progress
        snapshot.days[day] = modes
        save()
    }

    /// 当前组已用提示次数（未跟踪计划时返回 0）
    func hintUsed(mode: Mode) -> Int {
        snapshot.days[Self.dayKey()]?[mode.rawValue]?.hintUsed ?? 0
    }

    /// 持久化提示使用次数：中途退出再进入剩余词，额度不会刷新
    func setHintUsed(_ count: Int, mode: Mode) {
        let day = Self.dayKey()
        guard var modes = snapshot.days[day], var progress = modes[mode.rawValue] else { return }
        progress.hintUsed = max(0, count)
        modes[mode.rawValue] = progress
        snapshot.days[day] = modes
        save()
    }

    /// 提示用完后的「重新开始本轮」：整组从头开始，并从completed中移除本组词，
    /// 这样下次 nextGroup 会重新取出完整的 30 词，且提示额度恢复为 3 次。
    func restartCurrentGroup(mode: Mode) {
        let day = Self.dayKey()
        guard var modes = snapshot.days[day], var progress = modes[mode.rawValue] else { return }
        for key in progress.queue {
            progress.completed.removeAll { $0 == key }
        }
        progress.queue = []
        progress.index = 0
        progress.hintUsed = 0
        modes[mode.rawValue] = progress
        snapshot.days[day] = modes
        save()
    }

    func clear(book: WordBook, mode: Mode) {
        let day = Self.dayKey()
        snapshot.days[day]?[mode.rawValue] = nil
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: storageKey)
        }
        revision &+= 1
    }

    private static func key(_ word: Word) -> String {
        word.spelling.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func dayKey() -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }
}
