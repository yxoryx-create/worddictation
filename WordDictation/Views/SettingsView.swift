import SwiftUI

/// 设置：发音、语速、关于
struct SettingsView: View {

    @EnvironmentObject var speech: SpeechService
    @EnvironmentObject var libraryStore: WordLibraryStore
    @EnvironmentObject var settings: SettingsStore

    var body: some View {
        Form {
            Section("每日听写") {
                Stepper("每日新词：\(settings.dailyNewWordCount) 个",
                        value: $settings.dailyNewWordCount,
                        in: 1...200)
                Text("当天听写 = 新词数 + 遗忘曲线到期复习词。完成后可继续下一轮。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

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
                ForEach(libraryStore.customBooks) { book in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(book.name).font(.body)
                            Text("\(book.count) 词 · \(dateLabel(book.createdAt))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            libraryStore.deleteCustomBook(book)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
                if libraryStore.customBooks.isEmpty {
                    Text("尚无自定义词库")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                }
            }

            Section("关于") {
                LabeledContent("应用名称", value: "单词听写")
                LabeledContent("版本", value: "1.0.0")
                LabeledContent("技术栈", value: "SwiftUI + AVSpeech + Vision + 自绘画板")
            }

            Section("说明") {
                Text("本应用所有数据均保存在本机，不联网、不上传、不收集任何个人信息。朗读使用 iOS 系统语音引擎，手写识别使用系统 Vision 框架，全部在设备本地完成。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.large)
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
