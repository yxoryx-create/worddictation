import Foundation
import Combine

/// 历史成绩持久化：把每次完成的 QuizSession 存到 Documents/History/
///
/// 设计：
/// - JSON 持久化，每个 session 一个文件 <uuid>.json
/// - 提供 list / save / delete / clearAll 操作
/// - ObservableObject，UI 列表自动更新
final class HistoryStore: ObservableObject {

    static let shared = HistoryStore()

    @Published private(set) var sessions: [QuizSession] = []

    private let fileManager = FileManager.default

    private var historyDir: URL {
        let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first!
        let dir = docs.appendingPathComponent("History", isDirectory: true)
        if !fileManager.fileExists(atPath: dir.path) {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    private init() {
        reload()
    }

    // MARK: - Public

    func reload() {
        guard let urls = try? fileManager.contentsOfDirectory(at: historyDir,
                                                              includingPropertiesForKeys: nil,
                                                              options: [.skipsHiddenFiles]) else {
            sessions = []
            return
        }
        sessions = urls
            .filter { $0.pathExtension == "json" }
            .compactMap { url in
                guard let data = try? Data(contentsOf: url),
                      let s = try? JSONDecoder().decode(QuizSession.self, from: data) else {
                    return nil
                }
                return s
            }
            .sorted { ($0.startedAt) > ($1.startedAt) }
    }

    @discardableResult
    func save(_ session: QuizSession) -> QuizSession {
        var s = session
        if s.finishedAt == nil { s.finishedAt = Date() }
        let url = historyDir.appendingPathComponent("\(s.id.uuidString).json")
        if let data = try? JSONEncoder().encode(s) {
            try? data.write(to: url, options: .atomic)
        }
        // 替换或追加
        if let idx = sessions.firstIndex(where: { $0.id == s.id }) {
            sessions[idx] = s
        } else {
            sessions.insert(s, at: 0)
        }
        return s
    }

    func delete(_ session: QuizSession) {
        let url = historyDir.appendingPathComponent("\(session.id.uuidString).json")
        try? fileManager.removeItem(at: url)
        sessions.removeAll { $0.id == session.id }
    }

    func clearAll() {
        for s in sessions {
            let url = historyDir.appendingPathComponent("\(s.id.uuidString).json")
            try? fileManager.removeItem(at: url)
        }
        sessions.removeAll()
    }

    // MARK: - 统计

    /// 总听写次数
    var totalSessions: Int { sessions.count }

    /// 历史累计正确题数
    var totalCorrect: Int { sessions.reduce(0) { $0 + $1.correctCount } }

    /// 历史累计答题数
    var totalAnswered: Int { sessions.reduce(0) { $0 + $1.total } }

    /// 历史平均准确率
    var averageAccuracy: Double {
        totalAnswered == 0 ? 0 : Double(totalCorrect) / Double(totalAnswered)
    }

    /// 今天完成的听写会话（北京时间按自然日）
    var todaySessions: [QuizSession] {
        let cal = Calendar(identifier: .gregorian)
        return sessions.filter { s in
            guard let finished = s.finishedAt else { return false }
            return cal.isDate(finished, inSameDayAs: Date())
        }
    }

    /// 今日已听写题数
    var todayAnswered: Int { todaySessions.reduce(0) { $0 + $1.total } }

    /// 今日答对题数（= 今日已复习正确的词数）
    var todayCorrect: Int { todaySessions.reduce(0) { $0 + $1.correctCount } }
}
