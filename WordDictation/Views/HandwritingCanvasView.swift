import SwiftUI
import PencilKit
import UIKit
import Vision

/// 画板控制器：持有 PKCanvasView 引用，提供 snapshot / clear
final class CanvasController: ObservableObject {
    weak var canvas: PKCanvasView?

    /// 笔划数量变化需要驱动 SwiftUI 刷新（识别/清除按钮的可用状态）
    @Published var strokeCount: Int = 0

    /// 当前画板内容转 UIImage（透明背景，仅笔画）
    func snapshot() -> UIImage? {
        guard let canvas = canvas else { return nil }
        let drawing = canvas.drawing
        guard !drawing.strokes.isEmpty else { return nil }
        return drawing.image(from: canvas.bounds, scale: UIScreen.main.scale)
    }

    func clear() {
        canvas?.drawing = PKDrawing()
        strokeCount = 0
    }

    func syncStrokeCount() {
        strokeCount = canvas?.drawing.strokes.count ?? 0
    }

    var isEmpty: Bool {
        strokeCount == 0
    }
}

/// 手写画板：PencilKit 画板 + Vision 识别 一体化视图
///
/// 自包含：画板 + 识别按钮 + 清除按钮，识别结果通过 Binding 回填父视图
struct HandwritingCanvasView: View {

    @Binding var recognizedText: String
    @Binding var candidates: [String]
    @Binding var isRecognizing: Bool
    @Binding var errorMessage: String?

    @StateObject private var controller = CanvasController()

    var body: some View {
        VStack(spacing: 12) {
            CanvasRepresentable(controller: controller)
                .frame(height: 240)
                .contentShape(Rectangle())          // 让整块区域响应触摸
                .allowsHitTesting(true)             // 确保画板能收到手指事件
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color(.systemBackground))
                        .allowsHitTesting(false)    // 背景不拦截触摸
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(.gray.opacity(0.3))
                        .allowsHitTesting(false)    // 边框不拦截触摸
                )

            HStack(spacing: 12) {
                Button {
                    recognize()
                } label: {
                    Label(isRecognizing ? "识别中…" : "识别",
                          systemImage: isRecognizing ? "viewfinder.circle" : "viewfinder")
                        .font(.subheadline)
                }
                .buttonStyle(.bordered)
                .disabled(isRecognizing || controller.isEmpty)

                Button {
                    clear()
                } label: {
                    Label("清除", systemImage: "trash")
                        .font(.subheadline)
                }
                .buttonStyle(.bordered)
                .disabled(controller.isEmpty)
            }
        }
    }

    // MARK: - 识别

    private func recognize() {
        guard let image = controller.snapshot() else {
            errorMessage = "画板无内容"
            return
        }
        isRecognizing = true
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let result = try HandwritingRecognizer.recognize(image: image)
                DispatchQueue.main.async {
                    self.recognizedText = result.bestMatch
                    self.candidates = result.candidates
                    self.isRecognizing = false
                    if result.bestMatch.isEmpty {
                        self.errorMessage = "未识别到内容，请重新书写"
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self.recognizedText = ""
                    self.candidates = []
                    self.isRecognizing = false
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func clear() {
        controller.clear()
        recognizedText = ""
        candidates = []
    }
}

/// UIViewRepresentable：包装 PKCanvasView
struct CanvasRepresentable: UIViewRepresentable {
    @ObservedObject var controller: CanvasController

    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PKCanvasView()
        canvas.drawingPolicy = .anyInput        // 手指 + Apple Pencil 都能写
        canvas.tool = PKInkingTool(.pen, color: .label, width: 8)
        canvas.backgroundColor = UIColor.systemBackground
        canvas.isOpaque = false
        canvas.minimumZoomScale = 1
        canvas.maximumZoomScale = 1

        // PKCanvasView 继承自 UIScrollView。嵌在 SwiftUI ScrollView 里时，
        // 外层滚动手势会抢走手指触摸，导致画不出笔划。
        // 关闭自身滚动 + 让绘制手势优先，确保手指触摸落到画板上。
        canvas.isScrollEnabled = false
        canvas.delegate = context.coordinator
        canvas.drawingGestureRecognizer.delegate = context.coordinator

        controller.canvas = canvas
        return canvas
    }

    func updateUIView(_ uiView: PKCanvasView, context: Context) {
        // 无需更新；画板状态由用户操作维护
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller)
    }

    final class Coordinator: NSObject, PKCanvasViewDelegate, UIGestureRecognizerDelegate {
        private let controller: CanvasController

        init(controller: CanvasController) {
            self.controller = controller
        }

        /// 笔划变化时同步给 SwiftUI，刷新识别/清除按钮状态
        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            DispatchQueue.main.async {
                self.controller.syncStrokeCount()
            }
        }

        /// 允许绘制手势与其他手势同时识别，避免外层 ScrollView 吞掉手指触摸
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            return true
        }
    }
}
