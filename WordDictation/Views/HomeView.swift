import SwiftUI

/// 主菜单：词库入口 + 快速开始 + 统计概览
struct HomeView: View {

    @EnvironmentObject var libraryStore: WordLibraryStore
    @EnvironmentObject var historyStore: HistoryStore

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                headerCard
                statsCard
                quickStartSection
                librarySection
            }
            .padding()
        }
        .navigationTitle("单词听写")
        .navigationBarTitleDisplayMode(.large)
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
        VStack(alignment: .leading, spacing: 12) {
            Text("词库")
                .font(.headline)
            ForEach(libraryStore.allBooks) { book in
                NavigationLink {
                    WordBookSelectionView(preselectedBook: book)
                } label: {
                    bookRow(book)
                }
                .buttonStyle(.plain)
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
            Image(systemName: "chevron.right")
                .foregroundStyle(.tertiary)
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
