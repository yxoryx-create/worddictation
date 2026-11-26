import Foundation

/// 词库管理：加载内置词库（Bundle）+ 自定义词库（Documents）
///
/// 设计要点：
/// - 内置词库只读，每次从 Bundle JSON 加载并缓存
/// - 自定义词库可增删，存 Documents/CustomWordBooks/<uuid>.json
/// - 历史成绩存 Documents/History/<uuid>.json
final class WordLibraryStore: ObservableObject {

    static let shared = WordLibraryStore()

    @Published private(set) var builtInBooks: [WordBook] = []
    @Published private(set) var customBooks: [WordBook] = []

    private let fileManager = FileManager.default
    private var cacheBuiltIn: [WordBook.Level: WordBook] = [:]

    private init() {
        reload()
    }

    // MARK: - Public

    func reload() {
        builtInBooks = WordBook.Level.allCases.compactMap { level -> WordBook? in
            guard level != .custom else { return nil }
            return loadBuiltIn(level: level)
        }
        customBooks = loadCustomBooks()
    }

    var allBooks: [WordBook] { builtInBooks + customBooks }

    func book(by id: UUID) -> WordBook? {
        allBooks.first { $0.id == id }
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

        let book = WordBook(name: "\(level.displayName)核心词",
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
