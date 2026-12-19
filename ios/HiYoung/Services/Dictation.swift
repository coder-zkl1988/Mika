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
                    throw HiError.detail("请在系统设置中允许\(AppName.localized)使用麦克风。")
                }
                guard generation == id else { return }
                let permission: SFSpeechRecognizerAuthorizationStatus = await withCheckedContinuation { continuation in
                    SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
                }
                guard permission == .authorized, let recognizer = SFSpeechRecognizer(locale: Locale(identifier: AppLanguage.current.speechIdentifier)),
                      recognizer.isAvailable else { throw HiError.detail("语音识别不可用，请检查系统语音权限和网络。") }
                guard generation == id, app.currentID == draftID else { return }
                let audio = AVAudioSession.sharedInstance()
                try audio.setCategory(.record, mode: .measurement)
                try audio.setActive(true)
                let engine = AVAudioEngine()
                let input = engine.inputNode
                let format = input.outputFormat(forBus: 0)
                guard format.sampleRate > 0 && format.channelCount > 0 else {
                    try? audio.setActive(false)
                    throw HiError.detail("未检测到可用的麦克风。")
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
                        if error != nil, app.draft.text == original { app.error = "未识别到语音，请重试。" }
                        if ended { self.stop() }
                    }
                }
            } catch {
                guard generation == id else { return }
                stop()
                app.error = (error as? HiError)?.localizedDescription ?? "暂时无法使用语音输入。"
            }
        }
    }
}
