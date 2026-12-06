import SwiftUI
import UniformTypeIdentifiers
import UIKit

/// 导入自定义词库：UIDocumentPicker 选 CSV → 解析预览 → 命名 → 入库
struct ImportView: View {

    @EnvironmentObject var libraryStore: WordLibraryStore
    @Environment(\.dismiss) private var dismiss

    @State private var showPicker = false
    @State private var parsedWords: [Word] = []
    @State private var skippedCount = 0
    @State private var bookName: String = ""
    @State private var errorMessage: String?
    @State private var importSuccess = false

    var body: some View {
        Form {
            Section("说明") {
                Text("支持 CSV 文件，字段顺序：拼写,释义,音标,词性,例句\n至少需要前两列。支持逗号或分号分隔。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("操作") {
                Button {
                    showPicker = true
                } label: {
                    Label("选择 CSV 文件", systemImage: "doc.badge.plus")
                }

                if !parsedWords.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("解析结果")
                            .font(.headline)
                        Text("有效单词：\(parsedWords.count) 个")
                            .foregroundStyle(.green)
                        if skippedCount > 0 {
                            Text("跳过：\(skippedCount) 行（空行或重复）")
                                .foregroundStyle(.orange)
                        }
                    }

                    TextField("词库名称（可选）", text: $bookName)
                        .textFieldStyle(.roundedBorder)

                    Button {
                        saveBook()
                    } label: {
                        Label("导入并保存", systemImage: "tray.and.arrow.down.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }

            if !parsedWords.isEmpty {
                Section("预览（前 10 个）") {
                    ForEach(parsedWords.prefix(10)) { word in
                        VStack(alignment: .leading) {
                            Text(word.spelling).font(.body.weight(.medium))
                            Text(word.meaning).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }

            if let err = errorMessage {
                Section {
                    Text(err)
                        .foregroundStyle(.red)
                        .font(.caption)
                }
            }

            if importSuccess {
                Section {
                    Label("导入成功，可在首页词库列表查看", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Button("返回") { dismiss() }
                }
            }
        }
        .navigationTitle("导入词库")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .fileImporter(
            isPresented: $showPicker,
            allowedContentTypes: [.commaSeparatedText, .text, .plainText, .data],
            allowsMultipleSelection: false
        ) { result in
            handlePick(result)
        }
    }

    // MARK: - 处理选取

    private func handlePick(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else {
                errorMessage = "未选择文件"
                return
            }
            // 访问安全作用域
            let didAccess = url.startAccessingSecurityScopedResource()
            defer {
                if didAccess { url.stopAccessingSecurityScopedResource() }
            }

            do {
                let parsed = try CSVImporter.importFrom(url: url, level: "custom")
                parsedWords = parsed.words
                skippedCount = parsed.skipped
                errorMessage = parsed.words.isEmpty ? "CSV 中未找到有效单词" : nil
                // 默认词库名取文件名
                if bookName.isEmpty {
                    bookName = url.deletingPathExtension().lastPathComponent
                }
            } catch {
                errorMessage = error.localizedDescription
                parsedWords = []
                skippedCount = 0
            }

        case .failure(let err):
            errorMessage = "选择文件失败：\(err.localizedDescription)"
        }
    }

    private func saveBook() {
        guard !parsedWords.isEmpty else { return }
        let name = bookName.trimmingCharacters(in: .whitespacesAndNewlines)
        libraryStore.addCustomBook(name: name.isEmpty ? "自定义词库" : name,
                                   words: parsedWords)
        importSuccess = true
        parsedWords = []
        bookName = ""
    }
}
