import Foundation

/// CSV 导入器：从 .csv 文件加载单词到 [Word]
///
/// 支持两种格式：
/// 1. 完整字段：spelling,meaning,phonetic,pos,example
/// 2. 最小字段：spelling,meaning
///
/// 规则：
/// - 自动跳过空行、表头行（含 spelling/word 等关键字）
/// - 自动去重（按 spelling 小写）
/// - 容忍英文逗号和分号分隔符
/// - 容忍字段两端的双引号
struct CSVImporter {

    enum ImportError: LocalizedError {
        case readFailed(String)
        case noValidRows

        var errorDescription: String? {
            switch self {
            case .readFailed(let msg): return "文件读取失败：\(msg)"
            case .noValidRows:         return "CSV 中未找到有效单词行"
            }
        }
    }

    /// 从 URL 导入，返回 (Words, 跳过行数)
    static func importFrom(url: URL, level: String = "custom") throws -> (words: [Word], skipped: Int) {
        let content: String
        do {
            content = try String(contentsOf: url, encoding: .utf8)
        } catch {
            // 兼容 GBK 编码的中文 CSV
            if let gbk = try? String(contentsOf: url, encoding: String.Encoding(rawValue: 0x800003D8)) {
                content = gbk
            } else {
                throw ImportError.readFailed(error.localizedDescription)
            }
        }
        return parse(content: content, level: level)
    }

    /// 解析 CSV 字符串
    static func parse(content: String, level: String = "custom") -> (words: [Word], skipped: Int) {
        let lines = content
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: true)

        var words: [Word] = []
        var seen = Set<String>()
        var skipped = 0
        var headerSeen = false

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { skipped += 1; continue }

            // 跳过表头（仅第一次出现）
            if !headerSeen {
                let lower = trimmed.lowercased()
                if lower.contains("spelling") || lower.contains("word") && lower.contains("meaning") {
                    headerSeen = true
                    skipped += 1
                    continue
                }
            }

            let fields = splitCSVLine(String(trimmed))
            guard let word = Word.fromCSVRow(fields, level: level) else {
                skipped += 1
                continue
            }

            let key = word.spelling.lowercased()
            if seen.contains(key) {
                skipped += 1
                continue
            }
            seen.insert(key)
            words.append(word)
        }

        return (words, skipped)
    }

    /// 拆分一行 CSV，容忍引号包裹的字段
    private static func splitCSVLine(_ line: String) -> [String] {
        var fields: [String] = []
        var current = ""
        var inQuotes = false

        for ch in line {
            if ch == "\"" {
                inQuotes.toggle()
            } else if (ch == "," || ch == ";") && !inQuotes {
                fields.append(current)
                current = ""
            } else {
                current.append(ch)
            }
        }
        fields.append(current)
        return fields.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }
}
