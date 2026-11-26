import Foundation

/// 单词模型：核心数据单元
///
/// 设计说明：
/// - 全字段 Codable，便于从 JSON 词库加载、CSV 导入后序列化
/// - Identifiable 让 SwiftUI List / ForEach 直接渲染
/// - `level` 与 WordBook.Level 对齐，便于跨词库聚合统计
struct Word: Codable, Identifiable, Hashable {
    let id: UUID
    var spelling: String          // 单词拼写，如 "apple"
    var phonetic: String          // 音标，如 "/ˈæp.əl/"
    var partOfSpeech: String      // 词性，如 "n." "v."
    var meaning: String           // 中文释义，如 "苹果"
    var example: String           // 例句，如 "I eat an apple every day."
    var level: String             // 等级标签 primary/middle/high/cet4/cet6/custom

    private enum CodingKeys: String, CodingKey {
        case id, spelling, phonetic, partOfSpeech, meaning, example, level
    }

    init(id: UUID = UUID(),
         spelling: String,
         phonetic: String = "",
         partOfSpeech: String = "",
         meaning: String,
         example: String = "",
         level: String = "custom") {
        self.id = id
        self.spelling = spelling.trimmingCharacters(in: .whitespacesAndNewlines)
        self.phonetic = phonetic
        self.partOfSpeech = partOfSpeech
        self.meaning = meaning
        self.example = example
        self.level = level
    }

    /// 自定义解码：JSON 可省略 id（用 UUID() 自动生成），省略 level（默认 custom）
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        self.spelling = try c.decode(String.self, forKey: .spelling)
        self.phonetic = try c.decodeIfPresent(String.self, forKey: .phonetic) ?? ""
        self.partOfSpeech = try c.decodeIfPresent(String.self, forKey: .partOfSpeech) ?? ""
        self.meaning = try c.decode(String.self, forKey: .meaning)
        self.example = try c.decodeIfPresent(String.self, forKey: .example) ?? ""
        self.level = try c.decodeIfPresent(String.self, forKey: .level) ?? "custom"
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(spelling, forKey: .spelling)
        try c.encode(phonetic, forKey: .phonetic)
        try c.encode(partOfSpeech, forKey: .partOfSpeech)
        try c.encode(meaning, forKey: .meaning)
        try c.encode(example, forKey: .example)
        try c.encode(level, forKey: .level)
    }
}

extension Word {
    /// CSV 导入时的最小字段构造器（仅拼写 + 释义）
    static func fromCSVRow(_ row: [String], level: String = "custom") -> Word? {
        guard row.count >= 2 else { return nil }
        let spelling = row[0].trimmingCharacters(in: .whitespacesAndNewlines)
        let meaning = row[1].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !spelling.isEmpty, !meaning.isEmpty else { return nil }
        let phonetic = row.count > 2 ? row[2] : ""
        let pos = row.count > 3 ? row[3] : ""
        let example = row.count > 4 ? row[4] : ""
        return Word(spelling: spelling,
                    phonetic: phonetic,
                    partOfSpeech: pos,
                    meaning: meaning,
                    example: example,
                    level: level)
    }
}
