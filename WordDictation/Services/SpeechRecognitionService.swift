import Foundation
import Speech
import AVFoundation

/// 英文语音识别服务：权限申请 → 麦克风录音 → iOS Speech 识别 → 回调文本
///
/// 说明：识别由 iOS 系统 Speech framework 完成，支持设备上识别时优先本地，
/// 否则可能由系统联网处理；音频不会发送到本应用服务器。
@MainActor
final class SpeechRecognitionService: ObservableObject {

    @Published private(set) var isRecording = false
    @Published private(set) var recognizedText = ""
    @Published private(set) var errorMessage: String?
    @Published private(set) var authorizationStatus: SFSpeechRecognizerAuthorizationStatus = .notDetermined

    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?
    private var onResult: ((String) -> Void)?

    init() {
        recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
        authorizationStatus = SFSpeechRecognizer.authorizationStatus()
    }

    // MARK: - 权限

    func requestPermission(completion: @escaping (Bool) -> Void) {
        let current = SFSpeechRecognizer.authorizationStatus()
        authorizationStatus = current

        switch current {
        case .authorized:
            ensureMicrophonePermission(completion: completion)
        case .notDetermined:
            SFSpeechRecognizer.requestAuthorization { [weak self] status in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.authorizationStatus = status
                    if status == .authorized {
                        self.ensureMicrophonePermission(completion: completion)
                    } else {
                        self.errorMessage = "语音识别未授权，请在系统设置中允许。"
                        completion(false)
                    }
                }
            }
        case .denied, .restricted:
            errorMessage = "语音识别未授权，请在系统设置中允许。"
            completion(false)
        @unknown default:
            errorMessage = "当前设备暂不支持语音识别。"
            completion(false)
        }
    }

    private func ensureMicrophonePermission(completion: @escaping (Bool) -> Void) {
        let session = AVAudioSession.sharedInstance()
        switch session.recordPermission {
        case .granted:
            completion(true)
        case .denied:
            errorMessage = "麦克风未授权，请在系统设置中允许。"
            completion(false)
        case .undetermined:
            session.requestRecordPermission { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    if !granted { self.errorMessage = "麦克风未授权，请在系统设置中允许。" }
                    completion(granted)
                }
            }
        @unknown default:
            errorMessage = "无法访问麦克风。"
            completion(false)
        }
    }

    // MARK: - 录音控制

    func start(onResult: @escaping (String) -> Void) {
        guard !isRecording else { return }
        guard let recognizer = recognizer, recognizer.isAvailable else {
            errorMessage = "当前设备暂不支持英文语音识别，请检查系统语音识别设置。"
            return
        }

        self.onResult = onResult
        errorMessage = nil
        recognizedText = ""

        let audioSession = AVAudioSession.sharedInstance()
        do {
            try audioSession.setCategory(.record, mode: .measurement, options: .duckOthers)
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            errorMessage = "无法启动录音：\(error.localizedDescription)"
            self.onResult = nil
            return
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        // 支持设备上识别时优先本地，减少等待并保护隐私
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition

        let inputNode = audioEngine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)
        guard recordingFormat.sampleRate > 0 else {
            errorMessage = "无法读取麦克风音频格式。"
            cleanup()
            self.onResult = nil
            return
        }

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { buffer, _ in
            request.append(buffer)
        }

        recognitionRequest = request
        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            DispatchQueue.main.async {
                // 停止录音后到达的旧回调直接忽略，避免重复提交
                guard let self = self, self.audioEngine.isRunning else { return }

                if let result = result {
                    self.recognizedText = result.bestTranscription.formattedString
                    if result.isFinal {
                        self.finishRecording(notify: true)
                    }
                }

                if let error = error {
                    if self.recognizedText.isEmpty {
                        self.errorMessage = "识别失败：\(error.localizedDescription)"
                    }
                    self.finishRecording(notify: false)
                }
            }
        }

        audioEngine.prepare()
        do {
            try audioEngine.start()
            isRecording = true
        } catch {
            errorMessage = "无法开始录音：\(error.localizedDescription)"
            cleanup()
            self.onResult = nil
        }
    }

    func stop() {
        finishRecording(notify: true)
    }

    func cancel() {
        finishRecording(notify: false)
    }

    func clearError() {
        errorMessage = nil
    }

    // MARK: - Private

    private func finishRecording(notify: Bool) {
        let wasRecording = isRecording
        isRecording = false
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionRequest = nil
        recognitionTask = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)

        if notify && wasRecording {
            let text = recognizedText.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty {
                errorMessage = "没有听清，请再试一次。"
            } else {
                onResult?(text)
            }
        }
        onResult = nil
    }

    private func cleanup() {
        isRecording = false
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionRequest = nil
        recognitionTask = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    deinit {
        audioEngine.stop()
        recognitionTask?.cancel()
    }
}
