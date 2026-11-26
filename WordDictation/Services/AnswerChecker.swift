import Foundation

/// 答案判断：用户作答 vs 标准拼写
///
/// 匹配规则（可配置）：
/// - 大小写不敏感
/// - 忽略首尾空格
/// - 可选：忽略标点（只比较字母）
/// - 可选：模糊匹配 —— 编辑距离 ≤ tolerance 视为正确
///   （手写识别可能把 apple 识别成 appl，给一次容错）
struct AnswerChecker {

    struct Options {
        var ignoreCase: Bool = true
        var trimWhitespace: Bool = true
        var ignorePunctuation: Bool = true     // 只保留字母比较
        var fuzzyTolerance: Int = 0            // 允许的编辑距离，0 = 精确匹配
    }

    let options: Options

    init(options: Options = Options()) {
        self.options = options
    }

    /// 默认实例：精确 + 容错 1（手写场景的合理默认）
    static let `default` = AnswerChecker(options: Options(fuzzyTolerance: 1))

    /// 判断作答是否正确
    func check(userAnswer: String, correctSpelling: String) -> Bool {
        let a = normalize(userAnswer)
        let b = normalize(correctSpelling)

        if a == b { return true }
        if options.fuzzyTolerance > 0 {
            return editDistance(a, b) <= options.fuzzyTolerance
        }
        return false
    }

    /// 归一化字符串
    private func normalize(_ s: String) -> String {
        var result = s
        if options.trimWhitespace {
            result = result.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if options.ignorePunctuation {
            result = String(result.filter { $0.isLetter })
        }
        if options.ignoreCase {
            result = result.lowercased()
        }
        return result
    }

    /// Levenshtein 编辑距离
    /// 用于手写识别容错：apple / appl 距离 1，apple / applle 距离 1
    private func editDistance(_ a: String, _ b: String) -> Int {
        let aArr = Array(a)
        let bArr = Array(b)
        let m = aArr.count
        let n = bArr.count
        guard m > 0, n > 0 else { return max(m, n) }

        var dp = Array(repeating: Array(repeating: 0, count: n + 1), count: m + 1)
        for i in 0...m { dp[i][0] = i }
        for j in 0...n { dp[0][j] = j }

        for i in 1...m {
            for j in 1...n {
                if aArr[i - 1] == bArr[j - 1] {
                    dp[i][j] = dp[i - 1][j - 1]
                } else {
                    dp[i][j] = 1 + min(dp[i - 1][j],     // 删除
                                       dp[i][j - 1],     // 插入
                                       dp[i - 1][j - 1]) // 替换
                }
            }
        }
        return dp[m][n]
    }
}
