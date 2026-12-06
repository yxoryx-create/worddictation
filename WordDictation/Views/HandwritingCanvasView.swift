import SwiftUI
import UIKit
import Vision

/// 画板控制器：持有自绘画板引用，提供 snapshot / clear
final class CanvasController: ObservableObject {
    weak var canvas: DrawingCanvasView?

    /// 笔划数量变化需要驱动 SwiftUI 刷新（识别/清除按钮的可用状态）
    @Published var strokeCount: Int = 0

    /// 当前画板内容转 UIImage（白底黑字，适合 Vision OCR）
    func snapshot() -> UIImage? {
        guard let canvas = canvas else { return nil }
        return canvas.snapshotImage()
    }

    func clear() {
        canvas?.clearDrawing()
        strokeCount = 0
    }

    func syncStrokeCount() {
        strokeCount = canvas?.strokeCount ?? 0
    }

    var isEmpty: Bool {
        strokeCount == 0
    }
}

/// 手写画板：自绘 UIKit 画板 + Vision 识别 一体化视图
///
/// 不再使用 PencilKit：
/// - PKCanvasView 是 UIScrollView 子类，嵌在 SwiftUI ScrollView 里会抢手指触摸
/// - 自绘 UIView 直接用 touchesBegan/Moved，手指一定写入，且不受 PencilKit 手势代理影响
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
                .contentShape(Rectangle())
                .allowsHitTesting(true)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color(.systemBackground))
                        .allowsHitTesting(false)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(.gray.opacity(0.3))
                        .allowsHitTesting(false)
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

/// UIViewRepresentable：包装自绘画板
struct CanvasRepresentable: UIViewRepresentable {
    @ObservedObject var controller: CanvasController

    func makeUIView(context: Context) -> DrawingCanvasView {
        let canvas = DrawingCanvasView()
        canvas.onStrokeCountChanged = { [weak controller] count in
            DispatchQueue.main.async {
                controller?.strokeCount = count
            }
        }
        controller.canvas = canvas
        return canvas
    }

    func updateUIView(_ uiView: DrawingCanvasView, context: Context) {
        // 画板状态由用户操作维护，无需同步
    }
}

/// 纯 UIKit 手写画板：直接接收手指触摸，不依赖 PencilKit
final class DrawingCanvasView: UIView {

    private var strokes: [[CGPoint]] = []
    private var currentStroke: [CGPoint] = []

    var onStrokeCountChanged: ((Int) -> Void)?

    var strokeCount: Int {
        strokes.count
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        commonInit()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    private func commonInit() {
        backgroundColor = UIColor.systemBackground
        isOpaque = true
        isMultipleTouchEnabled = false
        isUserInteractionEnabled = true
        contentMode = .redraw
    }

    // MARK: - 触摸绘制

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let point = touches.first?.location(in: self) else { return }
        currentStroke = [point]
        setNeedsDisplay()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let point = touches.first?.location(in: self),
              !currentStroke.isEmpty else { return }
        currentStroke.append(point)
        setNeedsDisplay()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        finishStroke()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        finishStroke()
    }

    private func finishStroke() {
        guard !currentStroke.isEmpty else { return }
        strokes.append(currentStroke)
        currentStroke = []
        onStrokeCountChanged?(strokes.count)
        setNeedsDisplay()
    }

    // MARK: - 绘制与导出

    override func draw(_ rect: CGRect) {
        super.draw(rect)
        UIColor.systemBackground.setFill()
        UIRectFill(rect)
        paintStrokes()
    }

    private func paintStrokes() {
        let path = UIBezierPath()
        path.lineWidth = 7
        path.lineCapStyle = .round
        path.lineJoinStyle = .round

        let all = strokes + (currentStroke.isEmpty ? [] : [currentStroke])
        for stroke in all {
            guard let first = stroke.first else { continue }
            path.move(to: first)
            if stroke.count == 1 {
                path.addLine(to: first) // 点一下也留痕
            } else {
                for point in stroke.dropFirst() {
                    path.addLine(to: point)
                }
            }
        }

        UIColor.label.setStroke()
        path.stroke()
    }

    func clearDrawing() {
        strokes.removeAll()
        currentStroke = []
        onStrokeCountChanged?(0)
        setNeedsDisplay()
    }

    func snapshotImage() -> UIImage? {
        guard !strokes.isEmpty || !currentStroke.isEmpty else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = UIScreen.main.scale
        format.opaque = true
        return UIGraphicsImageRenderer(bounds: bounds, format: format).image { _ in
            UIColor.systemBackground.setFill()
            UIRectFill(bounds)
            paintStrokes()
        }
    }
}
