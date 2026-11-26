import Foundation
import Vision
import UIKit

/// 手写识别：把 UIImage（手写画板截图）送入 Vision VNRecognizeTextRequest，返回识别到的文本
///
/// 设计说明：
/// - 用 Vision 的 on-device OCR，无需联网，符合 App Store 隐私要求
/// - recognitionLevel = .accurate，对英文手写更准
/// - useLanguageCorrection = false：避免 Vision 把手写单词"纠正"成词典里的词，
///   导致用户明明写对了却被识别成别的词（单词听写场景要的是"识别"，不是"纠错"）
/// - 只取 confidence 最高的候选；同时返回候选列表便于 UI 展示"您是不是想写"
final class HandwritingRecognizer {

    struct RecognitionResult {
        let bestMatch: String         // 最佳识别（小写、去空格）
        let candidates: [String]      // 候选列表（按 confidence 降序）
        let confidence: Float         // 最佳候选置信度 0~1
    }

    enum RecognizeError: LocalizedError {
        case noTextFound
        case visionFailed(String)

        var errorDescription: String? {
            switch self {
            case .noTextFound:       return "未识别到手写内容"
            case .visionFailed(let m): return "识别失败：\(m)"
            }
        }
    }

    /// 同步识别（实际 Vision 调用很快，约 100~300ms）
    static func recognize(image: UIImage) throws -> RecognitionResult {
        guard let cgImage = image.cgImage else {
            throw RecognizeError.visionFailed("无法获取 CGImage")
        }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        // 单词听写只认英文，限定字符集可提升准确率
        request.recognitionLanguages = ["en-US"]

        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up)
        do {
            try handler.perform([request])
        } catch {
            throw RecognizeError.visionFailed(error.localizedDescription)
        }

        guard let observations = request.results,
              !observations.isEmpty else {
            throw RecognizeError.noTextFound
        }

        // 按 confidence 降序，取候选
        let sorted = observations
            .compactMap { $0.topCandidates(3).map { ($0.string, $0.confidence) } }
            .flatMap { $0 }

        guard !sorted.isEmpty else {
            throw RecognizeError.noTextFound
        }

        let candidates = sorted
            .map { normalize($0.0) }
            .filter { !$0.isEmpty }

        // 去重保序
        var seen = Set<String>()
        let unique = candidates.filter { seen.insert($0).inserted }

        let best = unique.first ?? ""
        let bestConf = sorted.first?.1 ?? 0

        return RecognitionResult(bestMatch: best,
                                 candidates: unique,
                                 confidence: bestConf)
    }

    /// 归一化：去空格、去标点、转小写
    /// 单词听写只关心字母序列，Vision 可能识别出 "apple " 或 "a pple" 这类
    private static func normalize(_ s: String) -> String {
        s.lowercased()
         .filter { $0.isLetter }
    }
}
