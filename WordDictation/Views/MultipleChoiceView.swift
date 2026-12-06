import SwiftUI

/// 选择题：显示英文单词，从多个中文释义中选出正确项
struct MultipleChoiceView: View {

    let word: Word
    let choices: [String]
    let selected: String?
    let onSelect: (String) -> Void

    var body: some View {
        VStack(spacing: 12) {
            Text("选出正确的中文意思")
                .font(.caption)
                .foregroundStyle(.secondary)

            ForEach(Array(choices.enumerated()), id: \.offset) { index, choice in
                Button {
                    onSelect(choice)
                } label: {
                    HStack(spacing: 12) {
                        Text("\(index + 1).")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(choice)
                            .font(.body)
                            .foregroundStyle(.primary)
                        Spacer()
                        if let selected = selected, selected == choice {
                            Image(systemName: choice == word.meaning ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(choice == word.meaning ? .green : .red)
                        }
                    }
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(backgroundColor(for: choice))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .disabled(selected != nil)
            }
        }
    }

    private func backgroundColor(for choice: String) -> Color {
        guard let selected = selected else { return Color(.secondarySystemBackground) }
        if selected == choice {
            return choice == word.meaning ? Color.green.opacity(0.15) : Color.red.opacity(0.15)
        }
        return Color(.secondarySystemBackground).opacity(0.6)
    }
}
