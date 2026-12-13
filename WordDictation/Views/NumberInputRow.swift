import SwiftUI

/// 数字文本框：只接受整数输入，自动收敛到指定范围，带数字键盘与「完成」收起按钮。
/// 用于替代 Stepper，让所有数量/范围设置都能直接键入。
struct NumberInputRow: View {
    let title: String
    @Binding var value: Int
    var range: ClosedRange<Int> = 1...9999
    var unit: String = ""

    @State private var text: String = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
            Spacer(minLength: 8)
            TextField("数字", text: $text)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 88)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onChange(of: text) { raw in
                    let digits = raw.filter { $0.isNumber }
                    if digits != raw {
                        text = digits
                        return
                    }
                    if let n = Int(digits) {
                        let clamped = min(max(n, range.lowerBound), range.upperBound)
                        if clamped != value { value = clamped }
                    }
                }
                .onChange(of: value) { newValue in
                    if Int(text) != newValue { text = "\(newValue)" }
                }
            if !unit.isEmpty {
                Text(unit).foregroundStyle(.secondary)
            }
        }
        .onAppear { text = "\(value)" }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                if focused {
                    Spacer()
                    Button("完成") { focused = false }
                }
            }
        }
    }
}
