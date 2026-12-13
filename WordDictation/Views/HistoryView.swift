import SwiftUI

/// 历史成绩列表
struct HistoryView: View {

    @EnvironmentObject var historyStore: HistoryStore
    @EnvironmentObject var flow: DictationFlowController
    @State private var showClearAlert = false

    var body: some View {
        Group {
            if historyStore.sessions.isEmpty {
                emptyState
            } else {
                List {
                    Section {
                        summaryRow
                    }
                    Section("听写记录") {
                        ForEach(historyStore.sessions) { session in
                            Button {
                                flow.navigate(to: .result(session), tab: 1)
                            } label: {
                                sessionRow(session)
                            }
                            .buttonStyle(.plain)
                        }
                        .onDelete(perform: deleteHistory)
                    }
                }
            }
        }
        .navigationTitle("历史成绩")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            if !historyStore.sessions.isEmpty {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(role: .destructive) {
                        showClearAlert = true
                    } label: {
                        Image(systemName: "trash")
                    }
                }
            }
        }
        .alert("清空全部历史？", isPresented: $showClearAlert) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) {
                historyStore.clearAll()
            }
        } message: {
            Text("此操作不可恢复，所有听写记录将被删除。")
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 48))
                .foregroundStyle(.tertiary)
            Text("还没有听写记录")
                .font(.headline)
            Text("完成第一次听写后，成绩会出现在这里")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var summaryRow: some View {
        HStack {
            summaryCell(value: "\(historyStore.totalSessions)", label: "听写次数")
            summaryCell(value: "\(historyStore.totalCorrect)", label: "累计正确")
            summaryCell(value: percent(historyStore.averageAccuracy), label: "平均准确率")
        }
        .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
    }

    private func summaryCell(value: String, label: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.title3.bold()).foregroundStyle(.blue)
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func sessionRow(_ session: QuizSession) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(session.bookName).font(.body.weight(.medium))
                Spacer()
                Text("\(Int((session.accuracy * 100).rounded()))%")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(accuracyColor(session.accuracy))
            }
            HStack(spacing: 8) {
                Text("\(session.correctCount)/\(session.total)")
                    .font(.caption)
                Text(dateLabel(session.startedAt))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func accuracyColor(_ v: Double) -> Color {
        switch v {
        case 0.9...:    return .green
        case 0.7..<0.9: return .blue
        case 0.5..<0.7: return .orange
        default:        return .red
        }
    }

    private func dateLabel(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.string(from: d)
    }

    private func percent(_ v: Double) -> String {
        "\(Int((v * 100).rounded()))%"
    }

    private func deleteHistory(at offsets: IndexSet) {
        for i in offsets {
            historyStore.delete(historyStore.sessions[i])
        }
    }
}
