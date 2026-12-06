import Foundation

/// 词库：一组单词的元数据 + 内容
///
/// 内置词库从 Bundle 加载 JSON，自定义词库从 Documents 加载。
/// 所有词库统一用这套结构，UI 不用区分来源。
struct WordBook: Codable, Identifiable, Hashable {
    let id: UUID
    var name: String              // 显示名，如 "小学核心词"
    var level: Level              // 等级枚举
    var words: [Word]             // 单词列表
    var isBuiltIn: Bool           // true=Bundle 内置，false=用户导入
    var createdAt: Date

    enum Level: String, Codable, CaseIterable {
        case test      = "test"      // 测试词库（默认内置）
        case primary   = "primary"   // 小学
        case middle    = "middle"    // 初中
        case high      = "high"      // 高中
        case cet4      = "cet4"      // 大学四级
        case cet6      = "cet6"      // 大学六级
        case custom    = "custom"    // 自定义

        var displayName: String {
            switch self {
            case .test:    return "测试"
            case .primary: return "小学"
            case .middle:  return "初中"
            case .high:    return "高中"
            case .cet4:    return "CET-4"
            case .cet6:    return "CET-6"
            case .custom:  return "自定义"
            }
        }

        /// 词库在 Bundle 中的 JSON 文件名
        var bundledFileName: String? {
            switch self {
            case .test:    return "test_words"
            case .primary: return "primary_words"
            case .middle:  return "middle_words"
            case .high:    return "high_words"
            case .cet4:    return "cet4_words"
            case .cet6:    return "cet6_words"
            case .custom:  return nil
            }
        }
    }

    init(id: UUID = UUID(),
         name: String,
         level: Level,
         words: [Word],
         isBuiltIn: Bool,
         createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.level = level
        self.words = words
        self.isBuiltIn = isBuiltIn
        self.createdAt = createdAt
    }
}

extension WordBook {
    /// 词库内单词总数
    var count: Int { words.count }

    /// 按起止序号（1-based）切片，越界自动收敛
    func slice(from start: Int, to end: Int) -> [Word] {
        guard !words.isEmpty else { return [] }
        let s = max(1, min(start, words.count))
        let e = max(s, min(end, words.count))
        return Array(words[(s - 1)..<e])
    }

    /// 随机取 n 个，不足则全返回
    func random(_ n: Int) -> [Word] {
        guard n < words.count else { return words }
        return Array(words.shuffled().prefix(n))
    }
}
