import SwiftUI
import UIKit
import Vision

/// 画板控制器：持有自绘画板引用，负责停笔计时与识别调度
final class CanvasController: ObservableObject {
    weak var canvas: DrawingCanvasView?

    /// 笔划数量变化驱动 SwiftUI 刷新（清除按钮可用状态）
    @Published var strokeCount: Int = 0

    /// 停笔多久后自动识别并提交（秒）
    static let autoSubmitDelay: Double = 0.9

    /// 计时到点后触发自动识别
    var onAutoRecognize: (() -> Void)?

    private var pendingWork: DispatchWorkItem?
    private var recognitionToken: UInt = 0

    var isEmpty: Bool { strokeCount == 0 }

    func snapshot() -> UIImage? { canvas?.snapshotImage() }

    func clear() {
        cancelPending()
        canvas?.clearDrawing()
        strokeCount = 0
    }

    func syncStrokeCount() { strokeCount = canvas?.strokeCount ?? 0 }

    /// 新笔划开始：撤销上一轮自动识别，并让在途识别结果失效
    func strokeDidBegin() {
        cancelPending()
    }

    /// 一笔结束：重新计时；停笔 autoSubmitDelay 后自动识别
    func strokeDidEnd() {
        guard !isEmpty else { return }
        cancelPending()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.pendingWork = nil
            self.onAutoRecognize?()
        }
        pendingWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.autoSubmitDelay, execute: work)
    }

    /// 开启一次识别并返回代号；期间若有新笔划，代号失效
    func beginRecognition() -> UInt {
        recognitionToken &+= 1
        return recognitionToken
    }

    func isCurrent(_ token: UInt) -> Bool { recognitionToken == token }

    /// 取消定时并作废在途识别
    func cancelPending() {
        pendingWork?.cancel()
        pendingWork = nil
        recognitionToken &+= 1
    }
}

/// 手写画板：自绘 UIKit 画板 + Vision 识别 一体化视图
///
/// 交互：落笔即画；停笔约 0.9 秒自动识别并提交，无需点按钮。
/// 识别期间再次落笔会作废本次识别，避免写下一个字母时误提交。
struct HandwritingCanvasView: View {
    @Binding var recognizedText: String
    @Binding var candidates: [String]
    @Binding var isRecognizing: Bool
    @Binding var errorMessage: String?

    /// 本题已作答后锁住画板，防止重复识别提交
    var isLocked: Bool
    /// 换题时递增，用于清空画板
    var resetToken: Int
    /// 画板高度：横屏会按可用高度收缩
    var canvasHeight: CGFloat
    /// 横屏紧凑模式：隐藏说明文字
    var compact: Bool
    var onAutoSubmit: (String) -> Void

    @StateObject private var controller = CanvasController()

    var body: some View {
        VStack(spacing: compact ? 8 : 12) {
            if !compact {
                Text("在下方画板手写单词，停笔后自动识别并提交")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            CanvasRepresentable(controller: controller, isEnabled: !isLocked)
                .frame(height: canvasHeight)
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
                if isRecognizing {
                    Label("识别中…", systemImage: "viewfinder.circle")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Button {
                    clear()
                } label: {
                    Label("清除重写", systemImage: "trash")
                        .font(.subheadline)
                }
                .buttonStyle(.bordered)
                .disabled(isLocked || isRecognizing || controller.isEmpty)
            }
        }
        .onAppear {
            // 先取出局部值，闭包只捕获 weak controller + Binding，不捕获 self，避免循环引用
            let textBinding = $recognizedText
            let candidatesBinding = $candidates
            let recognizingBinding = $isRecognizing
            let errorBinding = $errorMessage
            let submit = onAutoSubmit
            controller.onAutoRecognize = { [weak controller] in
                guard let controller = controller,
                      let image = controller.snapshot() else { return }
                HandwritingCanvasView.recognize(image: image,
                                                controller: controller,
                                                recognizedText: textBinding,
                                                candidates: candidatesBinding,
                                                isRecognizing: recognizingBinding,
                                                errorMessage: errorBinding,
                                                onSubmit: submit)
            }
        }
        .onChange(of: resetToken) { _ in
            controller.clear()
        }
        .onDisappear { controller.cancelPending() }
    }

    private func clear() {
        controller.clear()
        recognizedText = ""
        candidates = []
        errorMessage = nil
    }

    /// 异步识别；识别期间若用户再次落笔，本次结果直接作废
    private static func recognize(image: UIImage,
                                  controller: CanvasController,
                                  recognizedText: Binding<String>,
                                  candidates: Binding<[String]>,
                                  isRecognizing: Binding<Bool>,
                                  errorMessage: Binding<String?>,
                                  onSubmit: @escaping (String) -> Void) {
        let token = controller.beginRecognition()
        isRecognizing.wrappedValue = true
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let result = try HandwritingRecognizer.recognize(image: image)
                DispatchQueue.main.async {
                    // 期间用户重新落笔：本次识别作废，恢复可交互状态
                    guard controller.isCurrent(token) else {
                        isRecognizing.wrappedValue = false
                        return
                    }
                    recognizedText.wrappedValue = result.bestMatch
                    candidates.wrappedValue = result.candidates
                    isRecognizing.wrappedValue = false
                    if result.bestMatch.isEmpty {
                        errorMessage.wrappedValue = "未识别到内容，请重新书写"
                    } else {
                        // 自动提交成功后清空画板，避免下一笔误触发重复提交
                        controller.clear()
                        onSubmit(result.bestMatch)
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    guard controller.isCurrent(token) else {
                        isRecognizing.wrappedValue = false
                        return
                    }
                    recognizedText.wrappedValue = ""
                    candidates.wrappedValue = []
                    isRecognizing.wrappedValue = false
                    errorMessage.wrappedValue = error.localizedDescription
                }
            }
        }
    }
}

/// UIViewRepresentable：包装自绘画板
struct CanvasRepresentable: UIViewRepresentable {
    @ObservedObject var controller: CanvasController
    var isEnabled: Bool

    func makeUIView(context: Context) -> DrawingCanvasView {
        let canvas = DrawingCanvasView()
        canvas.isUserInteractionEnabled = isEnabled
        canvas.onStrokeCountChanged = { [weak controller] count in
            DispatchQueue.main.async { controller?.strokeCount = count }
        }
        canvas.onStrokeStarted = { [weak controller] in
            DispatchQueue.main.async { controller?.strokeDidBegin() }
        }
        canvas.onStrokeEnded = { [weak controller] in
            DispatchQueue.main.async { controller?.strokeDidEnd() }
        }
        controller.canvas = canvas
        return canvas
    }

    func updateUIView(_ uiView: DrawingCanvasView, context: Context) {
        uiView.isUserInteractionEnabled = isEnabled
        if !isEnabled { controller.cancelPending() }
    }
}

/// 纯 UIKit 手写画板：直接接收手指触摸，不依赖 PencilKit
final class DrawingCanvasView: UIView {

    private var strokes: [[CGPoint]] = []
    private var currentStroke: [CGPoint] = []

    var onStrokeCountChanged: ((Int) -> Void)?
    var onStrokeStarted: (() -> Void)?
    var onStrokeEnded: (() -> Void)?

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
        onStrokeStarted?()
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
        onStrokeEnded?()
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
        path.lineWidth = 3.5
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
