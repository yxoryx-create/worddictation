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
    @Published private(set) var audioLevel: Float = 0
    @Published private(set) var errorMessage: String?
    @Published private(set) var authorizationStatus: SFSpeechRecognizerAuthorizationStatus = .notDetermined
    /// 本次录音的本地文件地址，识别后可回放供个人评判
    @Published private(set) var recordedAudioURL: URL?
    @Published private(set) var isPlayingRecording = false

    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?
    private var onResult: ((String) -> Void)?
    private var silenceTimer: Timer?
    private var lastVoiceAt = Date.distantPast
    private var hasDetectedVoice = false
    /// 录音缓存文件（每次开始覆盖），存 Caches，无需长期保留
    private var audioFile: AVAudioFile?
    private var audioPlayer: AVAudioPlayer?
    private let playerDelegate = RecordingPlayerDelegate()

    private static var recordingFileURL: URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        return dir.appendingPathComponent("last_pronunciation_recording.caf")
    }

    init() {
        recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
        authorizationStatus = SFSpeechRecognizer.authorizationStatus()
        NotificationCenter.default.addObserver(
            forName: .recordingPlaybackFinished,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.isPlayingRecording = false
            self?.audioPlayer = nil
        }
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

        // 同步把麦克风数据落盘，识别后回放供用户自我评判
        let recURL = Self.recordingFileURL
        audioFile = try? AVAudioFile(forWriting: recURL, settings: recordingFormat.settings)
        recordedAudioURL = audioFile == nil ? nil : recURL
        let fileForTap = audioFile

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { [weak self] buffer, _ in
            request.append(buffer)
            try? fileForTap?.write(from: buffer)
            guard let channelData = buffer.floatChannelData?[0] else { return }
            let frameLength = Int(buffer.frameLength)
            guard frameLength > 0 else { return }
            var sum: Float = 0
            for i in 0..<frameLength {
                let sample = channelData[i]
                sum += sample * sample
            }
            let rms = sqrtf(sum / Float(frameLength))
            DispatchQueue.main.async {
                self?.audioLevel = rms
            }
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
            startSilenceMonitoring()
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
        stopRecordingPlayback()
        finishRecording(notify: false)
    }

    func clearError() {
        errorMessage = nil
    }

    // MARK: - 录音回放

    /// 回放用户刚才的录音，供与标准发音对比、自我评判
    func playRecording() {
        guard let url = recordedAudioURL,
              FileManager.default.fileExists(atPath: url.path) else {
            errorMessage = "暂无录音可回放。"
            return
        }
        stopRecordingPlayback()
        // 录音结束后会话被停用，回放前切回 playback
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.duckOthers])
        try? session.setActive(true, options: [])
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = playerDelegate
            player.prepareToPlay()
            audioPlayer = player
            player.play()
            isPlayingRecording = true
        } catch {
            errorMessage = "录音回放失败：\(error.localizedDescription)"
        }
    }

    func stopRecordingPlayback() {
        audioPlayer?.stop()
        audioPlayer = nil
        isPlayingRecording = false
    }

    /// 丢弃当前录音（换词/重答时调用），避免误回放上一题
    func clearRecording() {
        stopRecordingPlayback()
        recordedAudioURL = nil
    }

    // MARK: - Private

    /// 检测到人声后，持续静音 1 秒自动停止并提交识别结果。
    private func startSilenceMonitoring() {
        silenceTimer?.invalidate()
        lastVoiceAt = Date()
        hasDetectedVoice = false
        silenceTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self = self, self.isRecording else { return }
                if self.audioLevel > 0.012 {
                    self.hasDetectedVoice = true
                    self.lastVoiceAt = Date()
                }
                let silentFor = Date().timeIntervalSince(self.lastVoiceAt)
                if self.hasDetectedVoice, silentFor >= 1.0 {
                    self.finishRecording(notify: true)
                }
            }
        }
    }

    private func finishRecording(notify: Bool) {
        let wasRecording = isRecording
        silenceTimer?.invalidate()
        silenceTimer = nil
        audioLevel = 0
        isRecording = false
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionRequest = nil
        recognitionTask = nil
        audioFile = nil // 关闭写入句柄，文件已完整落盘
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
        silenceTimer?.invalidate()
        silenceTimer = nil
        audioLevel = 0
        isRecording = false
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionRequest = nil
        recognitionTask = nil
        audioFile = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    deinit {
        audioEngine.stop()
        recognitionTask?.cancel()
    }
}

/// AVAudioPlayer 回调：播放结束或中断时同步回放状态
private final class RecordingPlayerDelegate: NSObject, AVAudioPlayerDelegate {
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async {
            // 通过通知让服务清零状态，避免在 delegate 里持有服务造成循环引用
            NotificationCenter.default.post(name: .recordingPlaybackFinished, object: nil)
        }
    }
}

extension Notification.Name {
    static let recordingPlaybackFinished = Notification.Name("recordingPlaybackFinished")
}
