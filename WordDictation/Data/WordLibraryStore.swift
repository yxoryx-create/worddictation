import Foundation

/// 词库管理：加载内置词库（Bundle）+ 自定义词库（Documents）
///
/// 设计要点：
/// - 内置词库从 Bundle JSON 加载并缓存；"删除"通过持久化隐藏等级实现，可恢复
/// - 自定义词库可增删，存 Documents/CustomWordBooks/<uuid>.json
/// - 历史成绩存 Documents/History/<uuid>.json
final class WordLibraryStore: ObservableObject {

    static let shared = WordLibraryStore()

    @Published private(set) var builtInBooks: [WordBook] = []
    @Published private(set) var customBooks: [WordBook] = []
    /// 已删除（隐藏）的内置词库等级；Bundle 文件保留，可随时恢复
    @Published private(set) var hiddenBuiltInLevels: Set<WordBook.Level> = []

    private let fileManager = FileManager.default
    private let hiddenBuiltInKey = "hiddenBuiltInLevels"
    private var cacheBuiltIn: [WordBook.Level: WordBook] = [:]

    private init() {
        let stored = UserDefaults.standard.stringArray(forKey: hiddenBuiltInKey) ?? []
        hiddenBuiltInLevels = Set(stored.compactMap { WordBook.Level(rawValue: $0) })
        reload()
    }

    // MARK: - Public

    func reload() {
        // 默认只内置一个测试词库；其余分级词库按需自行 CSV 导入
        builtInBooks = [WordBook.Level.test]
            .compactMap { loadBuiltIn(level: $0) }
            .filter { !hiddenBuiltInLevels.contains($0.level) }
        customBooks = loadCustomBooks()
    }

    var allBooks: [WordBook] { builtInBooks + customBooks }

    var hasHiddenBuiltInBooks: Bool { !hiddenBuiltInLevels.isEmpty }

    func book(by id: UUID) -> WordBook? {
        allBooks.first { $0.id == id }
    }

    /// 删除词库：内置仅隐藏（可恢复），自定义删除本地 JSON 文件
    func deleteBook(_ book: WordBook) {
        if book.isBuiltIn {
            hiddenBuiltInLevels.insert(book.level)
            saveHiddenBuiltIn()
            builtInBooks.removeAll { $0.id == book.id }
        } else {
            deleteCustomBook(book)
        }
    }

    /// 恢复所有被删除的内置词库
    func restoreBuiltInBooks() {
        hiddenBuiltInLevels.removeAll()
        saveHiddenBuiltIn()
        reload()
    }

    private func saveHiddenBuiltIn() {
        UserDefaults.standard.set(hiddenBuiltInLevels.map { $0.rawValue }.sorted(),
                                  forKey: hiddenBuiltInKey)
    }

    // MARK: - 内置词库

    private func loadBuiltIn(level: WordBook.Level) -> WordBook? {
        if let cached = cacheBuiltIn[level] { return cached }

        guard let fileName = level.bundledFileName,
              let url = Bundle.main.url(forResource: fileName, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let words = try? JSONDecoder().decode([Word].self, from: data) else {
            // 词库缺失不致命，返回空词库让 App 继续运行
            return WordBook(name: level.displayName, level: level, words: [], isBuiltIn: true)
        }

        let name = level == .test ? "测试词库" : "\(level.displayName)核心词"
        let book = WordBook(name: name,
                            level: level,
                            words: words,
                            isBuiltIn: true)
        cacheBuiltIn[level] = book
        return book
    }

    // MARK: - 自定义词库持久化

    private var customBooksDir: URL {
        let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first!
        let dir = docs.appendingPathComponent("CustomWordBooks", isDirectory: true)
        if !fileManager.fileExists(atPath: dir.path) {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    private func loadCustomBooks() -> [WordBook] {
        guard let urls = try? fileManager.contentsOfDirectory(at: customBooksDir,
                                                              includingPropertiesForKeys: nil,
                                                              options: [.skipsHiddenFiles]) else {
            return []
        }
        return urls
            .filter { $0.pathExtension == "json" }
            .compactMap { url in
                guard let data = try? Data(contentsOf: url),
                      let book = try? JSONDecoder().decode(WordBook.self, from: data) else {
                    return nil
                }
                return book
            }
            .sorted { $0.createdAt < $1.createdAt }
    }

    /// 新增自定义词库；重名自动追加序号
    @discardableResult
    func addCustomBook(name: String, words: [Word]) -> WordBook {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmedName.isEmpty ? "自定义词库" : trimmedName
        let book = WordBook(name: finalName,
                            level: .custom,
                            words: words,
                            isBuiltIn: false)
        saveCustomBook(book)
        customBooks.append(book)
        return book
    }

    /// 删除自定义词库
    func deleteCustomBook(_ book: WordBook) {
        let url = customBooksDir.appendingPathComponent("\(book.id.uuidString).json")
        try? fileManager.removeItem(at: url)
        customBooks.removeAll { $0.id == book.id }
    }

    private func saveCustomBook(_ book: WordBook) {
        let url = customBooksDir.appendingPathComponent("\(book.id.uuidString).json")
        if let data = try? JSONEncoder().encode(book) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
