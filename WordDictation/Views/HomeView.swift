import SwiftUI

/// 主菜单：词库入口 + 快速开始 + 统计概览
struct HomeView: View {

    @EnvironmentObject var libraryStore: WordLibraryStore
    @EnvironmentObject var historyStore: HistoryStore

    @State private var bookToDelete: WordBook?

    var body: some View {
        List {
            Section {
                VStack(spacing: 20) {
                    headerCard
                    statsCard
                    quickStartSection
                }
                .padding()
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }
            librarySection
        }
        .listStyle(.plain)
        .navigationTitle("单词听写")
        .navigationBarTitleDisplayMode(.large)
        .confirmationDialog(
            "删除词库",
            isPresented: Binding(
                get: { bookToDelete != nil },
                set: { if !$0 { bookToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) {
                if let book = bookToDelete { libraryStore.deleteBook(book) }
                bookToDelete = nil
            }
            Button("取消", role: .cancel) { bookToDelete = nil }
        } message: {
            if let book = bookToDelete {
                Text(book.isBuiltIn
                     ? "内置词库将从列表移除，可点「恢复内置」找回。"
                     : "自定义词库文件将从设备删除，此操作不可恢复。")
            }
        }
    }

    // MARK: - 头部欢迎卡

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("今天听写了吗？")
                .font(.title2.bold())
            Text("选择一个词库开始练习")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color.blue.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - 统计卡

    private var statsCard: some View {
        HStack(spacing: 12) {
            statCell(title: "总题数", value: "\(historyStore.totalAnswered)")
            statCell(title: "正确数", value: "\(historyStore.totalCorrect)")
            statCell(title: "准确率", value: percent(historyStore.averageAccuracy))
        }
    }

    private func statCell(title: String, value: String) -> some View {
        VStack(spacing: 6) {
            Text(value)
                .font(.title3.bold())
                .foregroundStyle(.blue)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func percent(_ v: Double) -> String {
        let p = Int((v * 100).rounded())
        return "\(p)%"
    }

    // MARK: - 快速开始

    private var quickStartSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("快速开始")
                .font(.headline)
            NavigationLink {
                WordBookSelectionView()
            } label: {
                HStack {
                    Image(systemName: "play.circle.fill")
                        .font(.title2)
                    VStack(alignment: .leading) {
                        Text("开始听写")
                            .font(.body.weight(.semibold))
                        Text("选词库 → 选范围 → 开始")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundStyle(.tertiary)
                }
                .padding()
                .background(Color.blue)
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)

            NavigationLink {
                PronunciationSetupView()
            } label: {
                HStack {
                    Image(systemName: "mic.fill")
                        .font(.title3)
                    VStack(alignment: .leading) {
                        Text("发音跟读")
                            .font(.body.weight(.semibold))
                        Text("看中文读英文 · 语音识别匹配")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundStyle(.tertiary)
                }
                .padding()
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)

            NavigationLink {
                SlideshowSetupView()
            } label: {
                HStack {
                    Image(systemName: "rectangle.on.rectangle.angled")
                        .font(.title3)
                    VStack(alignment: .leading) {
                        Text("幻灯片展示")
                            .font(.body)
                        Text("整屏学习 · 自动播放朗读")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundStyle(.tertiary)
                }
                .padding()
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)

            NavigationLink {
                ImportView()
            } label: {
                HStack {
                    Image(systemName: "square.and.arrow.down")
                        .font(.title3)
                    Text("导入自定义词库")
                        .font(.body)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundStyle(.tertiary)
                }
                .padding()
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - 词库列表

    private var librarySection: some View {
        Section {
            // 删除选项不常驻，只在对应词库行左划后出现
            ForEach(libraryStore.allBooks) { book in
                NavigationLink {
                    WordBookSelectionView(preselectedBook: book)
                } label: {
                    bookRow(book)
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) {
                        bookToDelete = book
                    } label: {
                        Label("删除", systemImage: "trash")
                    }
                }
            }

            if libraryStore.allBooks.isEmpty {
                Text("词库已全部删除，可恢复内置词库或导入自定义词库。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
        } header: {
            HStack {
                Text("词库")
                    .font(.headline)
                Spacer()
                if libraryStore.hasHiddenBuiltInBooks {
                    Button {
                        libraryStore.restoreBuiltInBooks()
                    } label: {
                        Label("恢复内置", systemImage: "arrow.uturn.backward")
                            .font(.caption)
                    }
                    .buttonStyle(.borderless)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func bookRow(_ book: WordBook) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(book.name)
                    .font(.body.weight(.medium))
                HStack(spacing: 8) {
                    Label("\(book.count) 词", systemImage: "text.book.closed")
                        .font(.caption)
                    if book.isBuiltIn {
                        Label("内置", systemImage: "checkmark.seal")
                            .font(.caption)
                            .foregroundStyle(.green)
                    } else {
                        Label("自定义", systemImage: "person.crop.circle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
                .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

#Preview {
    NavigationStack {
        HomeView()
    }
    .environmentObject(WordLibraryStore.shared)
    .environmentObject(HistoryStore.shared)
    .environmentObject(SpeechService.shared)
    .environmentObject(SettingsStore.shared)
}
