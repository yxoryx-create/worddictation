import SwiftUI

/// 设置：发音、语速、词库管理、关于
struct SettingsView: View {

    @EnvironmentObject var speech: SpeechService
    @EnvironmentObject var libraryStore: WordLibraryStore
    @EnvironmentObject var settings: SettingsStore

    @State private var bookToDelete: WordBook?

    var body: some View {
        Form {
            Section("每日听写（仅听写模块）") {
                NumberInputRow(title: "每日新词",
                               value: $settings.dailyNewWordCount,
                               range: 1...9999,
                               unit: "个")
                Text("当天听写 = 新词数 + 遗忘曲线到期复习词。完成后可继续下一轮。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("该数量只作用于听写的「每日计划」；发音跟读、幻灯片展示在各自模块内单独设置范围。")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)

                Picker("默认输入方式", selection: settings.inputModeBinding) {
                    Text("手写识别").tag(QuizItem.InputMode.handwriting)
                    Text("键盘输入").tag(QuizItem.InputMode.keyboard)
                    Text("选择题").tag(QuizItem.InputMode.multipleChoice)
                }
            }

            Section("朗读") {
                Picker("发音", selection: $speech.accent) {
                    ForEach(SpeechService.Accent.allCases) { a in
                        Text(a.displayName).tag(a)
                    }
                }

                VStack(alignment: .leading) {
                    HStack {
                        Text("语速")
                        Spacer()
                        Text(rateLabel(speech.rate)).foregroundStyle(.secondary)
                    }
                    Slider(value: $speech.rate, in: 0.1...1.0, step: 0.05) {
                        Text("语速")
                    } minimumValueLabel: {
                        Image(systemName: "tortoise")
                    } maximumValueLabel: {
                        Image(systemName: "hare")
                    }
                }

                Button {
                    speech.speakWord("apple banana dictionary")
                } label: {
                    Label("试听", systemImage: "play.circle")
                }
            }

            Section("词库管理") {
                if libraryStore.hasHiddenBuiltInBooks {
                    Button {
                        libraryStore.restoreBuiltInBooks()
                    } label: {
                        Label("恢复内置词库", systemImage: "arrow.uturn.backward")
                    }
                }

                ForEach(libraryStore.allBooks) { book in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(book.name).font(.body)
                            Text("\(book.count) 词 · \(book.isBuiltIn ? "内置" : "自定义") · \(dateLabel(book.createdAt))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            bookToDelete = book
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
                if libraryStore.allBooks.isEmpty {
                    Text("词库已全部删除，可恢复内置或导入自定义词库。")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                }
                Text("左滑词库可删除。内置词库删除后可恢复；自定义词库删除后不可恢复。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Section("关于") {
                LabeledContent("应用名称", value: "单词听写")
                LabeledContent("版本", value: "1.0.3")
                LabeledContent("技术栈", value: "SwiftUI + AVSpeech + Speech + Vision + 自绘画板")
            }

            Section("说明") {
                Text("听写、手写识别和词库数据均在本机处理。发音跟读使用 iOS 系统语音识别，系统可能联网处理音频；音频不会上传到本应用服务器，也不会用于广告。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("设置")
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
                     ? "内置词库将从列表移除，可在本页或首页点「恢复内置」找回。"
                     : "自定义词库文件将从设备删除，此操作不可恢复。")
            }
        }
    }

    private func rateLabel(_ r: Float) -> String {
        String(format: "%.2f", r)
    }

    private func dateLabel(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }
}
