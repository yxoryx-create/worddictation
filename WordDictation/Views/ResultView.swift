import SwiftUI

/// 听写结果：统计 + 错题列表 + 再来一组 / 重练错题
struct ResultView: View {

    @EnvironmentObject var libraryStore: WordLibraryStore
    @EnvironmentObject var historyStore: HistoryStore
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var trainingProgress: TrainingProgressStore
    @EnvironmentObject var flow: DictationFlowController

    let session: QuizSession

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                summaryCard
                accuracyRing
                if !session.wrongItems.isEmpty {
                    wrongListSection
                    retryWrongSection
                }
                actionSection
            }
            .padding()
        }
        .navigationTitle("听写结果")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .tabBar)
    }

    /// 新一轮必须替换整条听写栈，而不是在结果页上继续压栈
    private func startNewRound(words: [Word], book: WordBook, tracksPlan: Bool) {
        // 开新轮：清掉该词库旧的续接存档，避免新会话又恢复到上一轮
        ActiveSessionStore.shared.clear(bookID: book.id)
        let key = "dictation|\(book.id.uuidString)|result|\(tracksPlan)|\(session.inputMode.rawValue)|\(session.speakMode.rawValue)"
        flow.start(book: book,
                   words: words,
                   inputMode: session.inputMode,
                   speakMode: session.speakMode,
                   tracksPlan: tracksPlan,
                   sessionKey: key)
    }

    // MARK: - 概要卡

    private var summaryCard: some View {
        VStack(spacing: 10) {
            Text(session.correctCount == session.total ? "全部正确！" : "听写完成")
                .font(.title.bold())
                .foregroundStyle(session.correctCount == session.total ? .green : .primary)

            HStack(spacing: 24) {
                statBlock(value: "\(session.correctCount)", label: "正确")
                Divider().frame(height: 40)
                statBlock(value: "\(session.total - session.correctCount)", label: "错误")
                Divider().frame(height: 40)
                statBlock(value: "\(session.total)", label: "总题数")
            }

            Text("\(bookLabel) · \(dateLabel)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func statBlock(value: String, label: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.title2.bold())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var bookLabel: String { session.bookName }
    private var dateLabel: String {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f.string(from: session.startedAt)
    }

    // MARK: - 准确率环

    private var accuracyRing: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .stroke(Color.gray.opacity(0.2), lineWidth: 12)
                Circle()
                    .trim(from: 0, to: session.accuracy)
                    .stroke(accuracyColor, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut, value: session.accuracy)
                VStack(spacing: 2) {
                    Text("\(Int((session.accuracy * 100).rounded()))%")
                        .font(.title.bold())
                    Text("准确率").font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(width: 120, height: 120)
        }
    }

    private var accuracyColor: Color {
        switch session.accuracy {
        case 0.9...:     return .green
        case 0.7..<0.9:  return .blue
        case 0.5..<0.7:  return .orange
        default:         return .red
        }
    }

    // MARK: - 错题列表

    private var wrongListSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("错题列表（\(session.wrongItems.count)）")
                .font(.headline)
            ForEach(session.wrongItems) { item in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(item.word.spelling)
                            .font(.body.weight(.semibold))
                        Spacer()
                        Text(item.word.meaning)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 8) {
                        Text("你写：")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(item.userAnswer.isEmpty ? "（未作答）" : item.userAnswer)
                            .font(.callout)
                            .foregroundStyle(.red)
                    }
                    if !item.word.phonetic.isEmpty {
                        Text(item.word.phonetic)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding()
                .background(Color.red.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
    }

    // MARK: - 重练错题

    private var retryWrongSection: some View {
        Button {
            let words = session.wrongItems.map { $0.word }
            let book = WordBook(name: "错题重练",
                                level: .custom,
                                words: words,
                                isBuiltIn: false)
            startNewRound(words: words, book: book, tracksPlan: false)
        } label: {
            Label("重练错题（\(session.wrongItems.count) 词）",
                  systemImage: "arrow.clockwise")
                .frame(maxWidth: .infinity)
                .padding()
        }
        .buttonStyle(.borderedProminent)
        .tint(.orange)
    }

    // MARK: - 底部操作

    private var actionSection: some View {
        VStack(spacing: 12) {
            Button {
                // 下一轮：新词 + 到期复习词（按当前每日新词数设置）
                if let book = libraryStore.book(by: session.bookId) {
                    let reviewPool = ReviewStore.shared.allKnownWords
                    let plan = ReviewStore.shared.dailyPlan(
                        newWordsFrom: book.words,
                        reviewPool: reviewPool,
                        newCount: settings.dailyNewWordCount
                    )
                    let words = trainingProgress.nextGroup(from: book,
                                                           mode: .dictation,
                                                           count: max(1, settings.dailyNewWordCount),
                                                           plannedWords: plan,
                                                           wordPool: reviewPool.isEmpty ? book.words : reviewPool)
                    startNewRound(words: words, book: book, tracksPlan: true)
                }
            } label: {
                Label("进入下一轮（新词 + 复习）", systemImage: "arrow.right.circle.fill")
                    .frame(maxWidth: .infinity)
                    .padding()
            }
            .buttonStyle(.borderedProminent)

            Button {
                // 再来一组：用同一词库重新随机
                if let book = libraryStore.book(by: session.bookId) {
                    let words = book.words.shuffled()
                    let randomBook = WordBook(name: "全词库随机",
                                              level: .custom,
                                              words: words,
                                              isBuiltIn: false)
                    startNewRound(words: words, book: randomBook, tracksPlan: false)
                }
            } label: {
                Label("再来一组（全词库随机）", systemImage: "shuffle")
                    .frame(maxWidth: .infinity)
                    .padding()
            }
            .buttonStyle(.bordered)

            Button {
                flow.goHome()
            } label: {
                Text("返回首页")
                    .frame(maxWidth: .infinity)
                    .padding()
            }
            .buttonStyle(.bordered)
        }
    }
}
