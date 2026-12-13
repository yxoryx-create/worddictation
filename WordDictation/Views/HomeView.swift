import SwiftUI

/// 主菜单：词库入口 + 快速开始 + 统计概览
struct HomeView: View {

    @EnvironmentObject var libraryStore: WordLibraryStore
    @EnvironmentObject var historyStore: HistoryStore
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var flow: DictationFlowController

    @ObservedObject private var reviewStore = ReviewStore.shared

    @State private var bookToDelete: WordBook?

    var body: some View {
        List {
            Section {
                VStack(spacing: 20) {
                    headerCard
                    statsCard
                }
                .padding()
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }

            // 每个快捷入口必须是独立的 List row。
            // 统一用 Button + 导航路径跳转，避免 NavigationLink 在 List 行尾显示 `>`。
            Section {
                quickEntry(icon: "play.circle.fill", title: "开始听写",
                           subtitle: "选词库 → 选范围 → 开始", highlighted: true,
                           route: .wordBookSelection(nil))
                quickEntry(icon: "mic.fill", title: "发音跟读",
                           subtitle: "看中文读英文 · 语音识别匹配",
                           route: .pronunciationSetup)
                quickEntry(icon: "rectangle.on.rectangle.angled", title: "幻灯片展示",
                           subtitle: "整屏学习 · 自动播放朗读",
                           route: .slideshowSetup)
                quickEntry(icon: "square.and.arrow.down", title: "导入自定义词库",
                           route: .importCSV)
            } header: {
                Text("快速开始")
                    .font(.headline)
                    .padding(.horizontal, 16)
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

    /// 今日已听写：今天完成的题数；今日已复习：今天答对的词数；
    /// 需听写：今日计划剩余的新词数；需复习：全部词库到期的复习词数。
    private var statsCard: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                statCell(title: "今日已听写", value: "\(historyStore.todayAnswered)", color: .blue)
                statCell(title: "今日已复习", value: "\(historyStore.todayCorrect)", color: .green)
            }
            HStack(spacing: 12) {
                statCell(title: "需听写", value: "\(newWordsDueToday)", color: .orange)
                statCell(title: "需复习", value: "\(reviewDueCount)", color: .purple)
            }
            HStack(spacing: 12) {
                statCell(title: "累计听写", value: "\(historyStore.totalAnswered)", color: .blue)
                statCell(title: "总准确率", value: percent(historyStore.averageAccuracy), color: .blue)
            }
        }
    }

    /// 今日还需听写的新词数：当前词库尚未学过/需重学的词，最多取每日设置数量
    private var newWordsDueToday: Int {
        let fresh = libraryStore.allBooks.flatMap { $0.words }
            .filter { reviewStore.isNew($0) || reviewStore.needsRelearn($0) }
        return min(fresh.count, settings.dailyNewWordCount)
    }

    /// 需复习：全部词库中按遗忘曲线到期的词（跨词库）
    private var reviewDueCount: Int {
        reviewStore.dueCount(in: reviewStore.allKnownWords)
    }

    private func statCell(title: String, value: String, color: Color) -> some View {
        VStack(spacing: 6) {
            Text(value)
                .font(.title3.bold())
                .foregroundStyle(color)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func percent(_ v: Double) -> String {
        let p = Int((v * 100).rounded())
        return "\(p)%"
    }

    // MARK: - 快速开始

    /// 单个快捷入口 = 单个 List row，用 Button 推导航路径，不带系统 `>` 箭头
    private func quickEntry(
        icon: String,
        title: String,
        subtitle: String? = nil,
        highlighted: Bool = false,
        route: DictationFlowController.Route
    ) -> some View {
        Button {
            flow.navigate(to: route)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(highlighted ? .title2 : .title3)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body.weight(highlighted ? .semibold : .regular))
                    if let subtitle = subtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }
            .padding()
            .background(highlighted ? Color.blue : Color(.secondarySystemBackground))
            .foregroundStyle(highlighted ? Color.white : Color.primary)
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    // MARK: - 词库列表

    private var librarySection: some View {
        Section {
            // 仅自定义词库左划出现删除；内置词库不可删除
            ForEach(libraryStore.allBooks) { book in
                bookNavigationRow(book)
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

    /// 词库行：内置词库不可删除，左划删除只对自定义词库生效
    private func bookNavigationRow(_ book: WordBook) -> some View {
        Button {
            flow.navigate(to: .wordBookSelection(book))
        } label: {
            bookRow(book)
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if !book.isBuiltIn {
                Button(role: .destructive) {
                    bookToDelete = book
                } label: {
                    Label("删除", systemImage: "trash")
                }
            }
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
    .environmentObject(DictationFlowController())
}
