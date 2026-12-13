import Foundation

/// 单个单词的复习状态（按拼写小写作为唯一键，跨词库通用）
struct WordReview: Codable, Hashable, Identifiable {
    var key: String              // 小写拼写
    var spelling: String
    var repetition: Int          // 连续答对次数
    var intervalDays: Int        // 当前复习间隔（天）
    var dueAt: Date              // 下次到期时间
    var lastReviewedAt: Date
    var totalCorrect: Int
    var totalWrong: Int

    var id: String { key }
}

/// 遗忘曲线复习调度
///
/// 规则（简化 SM-2 阶梯）：
/// - 答对：间隔按 1 → 2 → 4 → 7 → 15 → 30 → 60 → 120 天递增
/// - 答错 / 跳过：间隔归零，只能作为新词/普通练习再出现，不算到期复习
/// - 只有至少答对过一次、且间隔到期的词才进入「到期复习」
///
/// 持久化到 Documents/Review/reviews.json，与历史成绩互不干扰。
final class ReviewStore: ObservableObject {

    static let shared = ReviewStore()

    @Published private(set) var reviews: [String: WordReview] = [:]

    /// 复习间隔阶梯（天）
    private let ladder = [1, 2, 4, 7, 15, 30, 60, 120]
    private let wrongRetryMinutes = 10

    private let fileManager = FileManager.default

    private var reviewFile: URL {
        let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first!
        let dir = docs.appendingPathComponent("Review", isDirectory: true)
        if !fileManager.fileExists(atPath: dir.path) {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir.appendingPathComponent("reviews.json")
    }

    private init() { load() }

    // MARK: - Public

    /// 记录一次作答结果，安排下次出现时间
    func record(word: Word, correct: Bool) {
        let key = Self.normalizedKey(word.spelling)
        guard !key.isEmpty else { return }

        var r = reviews[key] ?? WordReview(key: key,
                                           spelling: word.spelling,
                                           repetition: 0,
                                           intervalDays: 0,
                                           dueAt: Date(),
                                           lastReviewedAt: Date(),
                                           totalCorrect: 0,
                                           totalWrong: 0)
        let now = Date()

        if correct {
            let idx = min(r.repetition, ladder.count - 1)
            r.intervalDays = ladder[idx]
            r.repetition = min(r.repetition + 1, ladder.count)
            r.totalCorrect += 1
            r.dueAt = Calendar.current.date(byAdding: .day,
                                            value: r.intervalDays,
                                            to: now) ?? now.addingTimeInterval(Double(r.intervalDays) * 86400)
        } else {
            r.repetition = 0
            r.intervalDays = 0
            r.totalWrong += 1
            r.dueAt = now.addingTimeInterval(Double(wrongRetryMinutes) * 60)
        }

        r.spelling = word.spelling
        r.lastReviewedAt = now
        reviews[key] = r
        save()
    }

    /// 是否从未学过（复习记录里没有该词）
    func isNew(_ word: Word) -> Bool {
        reviews[Self.normalizedKey(word.spelling)] == nil
    }

    /// 是否属于「到期复习」：
    /// 必须有复习记录、至少答对过一次（repetition > 0）、
    /// 且已按艾宾浩斯阶梯到达下次复习时间。答错重置的词与没学过的词都不算。
    func isDue(_ word: Word) -> Bool {
        guard let r = reviews[Self.normalizedKey(word.spelling)] else { return false }
        guard r.repetition > 0, r.intervalDays > 0 else { return false }
        return r.dueAt <= Date()
    }

    /// 答错过、间隔归零的词：不算到期复习，但要当成待重新学习的词回到每日计划
    func needsRelearn(_ word: Word) -> Bool {
        guard let r = reviews[Self.normalizedKey(word.spelling)] else { return false }
        return r.repetition == 0
    }

    /// 生成“今日计划”：新词严格等于设置数量，复习词额外追加、不占新词名额。
    /// 复习词从 reviewPool（全部词库）里取，实现跨词库共享复习。
    /// - Parameters:
    ///   - newWords: 当前词库的词，作为新词来源
    ///   - reviewPool: 全部词库的词，作为复习词来源（跨词库）
    ///   - newCount: 每日新词数量（只约束新词数，不影响复习词）
    func dailyPlan(newWordsFrom newWords: [Word],
                   reviewPool: [Word],
                   newCount: Int) -> [Word] {
        let limit = max(0, newCount)
        let fresh = newWords.filter { isNew($0) || needsRelearn($0) }
        let pickedNew = Array(fresh.prefix(limit))
        let review = dueWords(from: reviewPool)
        // 复习词与新词互斥（新词无复习记录/间隔归零，复习词 repetition>0），保险去重
        let normalize: (String) -> String = { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        let reviewKeys = Set(review.map { normalize($0.spelling) })
        let uniqueNew = pickedNew.filter { !reviewKeys.contains(normalize($0.spelling)) }
        return uniqueNew + review
    }

    /// 便利重载：复习池与新词来源相同（单库场景）
    func dailyPlan(from words: [Word], newCount: Int) -> [Word] {
        dailyPlan(newWordsFrom: words, reviewPool: words, newCount: newCount)
    }

    /// 跨词库今日计划：新词来自当前词库，复习词来自全部词库。
    /// 任意词库有到期词都要复习，与当前正在学哪个词库无关。
    func dailyPlanAcrossBooks(from words: [Word], newCount: Int) -> [Word] {
        dailyPlan(newWordsFrom: words, reviewPool: allKnownWords, newCount: newCount)
    }

    /// 全部词库中的词，作为跨词库复习池
    var allKnownWords: [Word] {
        WordLibraryStore.shared.allBooks.flatMap { $0.words }
    }

    /// 今天复习过的词数（含答对/答错，按最近复习时间统计）
    var reviewedTodayCount: Int {
        let cal = Calendar.current
        return reviews.values.filter { cal.isDateInToday($0.lastReviewedAt) }.count
    }

    /// 从词库中取出所有到期词，按到期时间从早到晚
    func dueWords(from words: [Word]) -> [Word] {
        words.filter { isDue($0) }.sorted { lhs, rhs in
            let ld = reviews[Self.normalizedKey(lhs.spelling)]?.dueAt ?? .distantPast
            let rd = reviews[Self.normalizedKey(rhs.spelling)]?.dueAt ?? .distantPast
            return ld < rd
        }
    }

    func dueCount(in words: [Word]) -> Int {
        words.filter { isDue($0) }.count
    }

    /// 供 UI 展示：“3 天后复习” / “10 分钟后复习”
    func nextText(for word: Word) -> String? {
        guard let r = reviews[Self.normalizedKey(word.spelling)] else { return nil }
        if r.intervalDays > 0 {
            return "\(r.intervalDays) 天后复习"
        }
        let remain = r.dueAt.timeIntervalSinceNow
        if remain <= 0 { return "现在可复习" }
        let minutes = max(1, Int(remain / 60))
        return "\(minutes) 分钟后复习"
    }

    /// 清除全部复习进度（设置页备用）
    func resetAll() {
        reviews.removeAll()
        try? fileManager.removeItem(at: reviewFile)
    }

    // MARK: - Private

    private static func normalizedKey(_ spelling: String) -> String {
        spelling.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func load() {
        guard let data = try? Data(contentsOf: reviewFile),
              let list = try? JSONDecoder().decode([WordReview].self, from: data) else { return }
        var map: [String: WordReview] = [:]
        for r in list where !r.key.isEmpty { map[r.key] = r }
        reviews = map
    }

    private func save() {
        let list = reviews.values.sorted { $0.dueAt < $1.dueAt }
        guard let data = try? JSONEncoder().encode(list) else { return }
        try? data.write(to: reviewFile, options: .atomic)
    }
}
