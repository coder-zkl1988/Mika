import AVFoundation
import Speech
import Observation

@MainActor
@Observable
final class Dictation {
    var listening = false
    private var generation = UUID()
    private var engine: AVAudioEngine?
    private var recognition: SFSpeechRecognitionTask?
    private var request: SFSpeechAudioBufferRecognitionRequest?

    func stop() {
        generation = UUID()
        listening = false
        if let engine {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        engine = nil
        request?.endAudio()
        request = nil
        recognition?.cancel()
        recognition = nil
    }

    func toggle(app: AppStore) {
        if listening { stop(); return }
        let id = UUID(), draftID = app.currentID
        generation = id
        listening = true
        let original = app.draft.text
        Task { [self] in
            do {
                guard await AVAudioApplication.requestRecordPermission() else {
                    throw HiError.detail(L10n.text("请在系统设置中允许\(AppName.localized)使用麦克风。", "請在系統設定中允許\(AppName.localized)使用麥克風。", "Allow \(AppName.localized) to use the microphone in Settings."))
                }
                guard generation == id else { return }
                let permission: SFSpeechRecognizerAuthorizationStatus = await withCheckedContinuation { continuation in
                    SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
                }
                guard permission == .authorized, let recognizer = SFSpeechRecognizer(locale: Locale(identifier: AppLanguage.current.speechIdentifier)),
                      recognizer.isAvailable else { throw HiError.detail(L10n.text("语音识别不可用，请检查系统语音权限和网络。", "語音辨識無法使用，請檢查系統語音權限和網路。", "Speech recognition is unavailable. Check the Speech Recognition permission and your network.")) }
                guard generation == id, app.currentID == draftID else { return }
                let audio = AVAudioSession.sharedInstance()
                try audio.setCategory(.record, mode: .measurement)
                try audio.setActive(true)
                let engine = AVAudioEngine()
                let input = engine.inputNode
                let format = input.outputFormat(forBus: 0)
                guard format.sampleRate > 0 && format.channelCount > 0 else {
                    try? audio.setActive(false)
                    throw HiError.detail(L10n.text("未检测到可用的麦克风。", "未偵測到可用的麥克風。", "No working microphone was found."))
                }
                let request = SFSpeechAudioBufferRecognitionRequest()
                request.shouldReportPartialResults = true
                if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
                self.request = request
                input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
                self.engine = engine
                engine.prepare()
                try engine.start()
                recognition = recognizer.recognitionTask(with: request) { [weak self] result, error in
                    let text = result?.bestTranscription.formattedString
                    let ended = result?.isFinal == true || error != nil
                    Task { @MainActor in
                        guard let self, self.generation == id else { return }
                        guard app.currentID == draftID else { self.stop(); return }
                        if let text { app.draft.text = original + text }
                        if error != nil, app.draft.text == original { app.error = L10n.text("未识别到语音，请重试。", "未辨識到語音，請重試。", "No speech was recognized. Please try again.") }
                        if ended { self.stop() }
                    }
                }
            } catch {
                guard generation == id else { return }
                stop()
                app.error = (error as? HiError)?.localizedDescription ?? L10n.text("暂时无法使用语音输入。", "暫時無法使用語音輸入。", "Voice input is temporarily unavailable.")
            }
        }
    }
}
