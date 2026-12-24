import AVFoundation
import Foundation
import Observation

extension HarnessAPI {
    func audio(_ account: EnterpriseSession, recording: Data? = nil, text: String? = nil) async throws -> Data {
        let role = recording == nil ? "tts" : "asr"
        var request = http.request(Server.api(account.origin).appending(path: "ai-tools/" + role), token: account.access)
        request.httpMethod = "POST"
        if let recording {
            request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            request.httpBody = recording
        } else {
            guard let text, !text.isEmpty, text.count <= 5000 else { throw HiError.limit }
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("audio/pcm", forHTTPHeaderField: "Accept")
            request.httpBody = try JSONEncoder().encode(["text": text, "voice_id": "stella", "format": "pcm"])
        }
        let (data, response) = try await http.urlSession.data(for: request)
        try HTTPClient.check(response)
        guard !data.isEmpty, data.count < 24 * 1024 * 1024,
              recording != nil || (response.mimeType == "audio/pcm" && data.count.isMultiple(of: 2)) else { throw HiError.invalidResponse }
        return data
    }
}

/// The enterprise gateway expects a canonical 44-byte mono WAV header.
enum VoiceContainer {
    static func wav(_ pcm: Data, sampleRate: UInt32) -> Data {
        var result = Data("RIFF".utf8)
        func append<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { result.append(contentsOf: $0) } }
        append(UInt32(pcm.count + 36)); result.append(Data("WAVEfmt ".utf8)); append(UInt32(16))
        append(UInt16(1)); append(UInt16(1)); append(sampleRate); append(sampleRate * 2)
        append(UInt16(2)); append(UInt16(16)); result.append(Data("data".utf8)); append(UInt32(pcm.count))
        result.append(pcm)
        return result
    }

    static func recording(_ url: URL) throws -> Data {
        let source = try AVAudioFile(forReading: url, commonFormat: .pcmFormatInt16, interleaved: false)
        guard source.processingFormat.sampleRate == 16000, source.processingFormat.channelCount == 1,
              source.length > 0, source.length <= 120 * 16000,
              let buffer = AVAudioPCMBuffer(pcmFormat: source.processingFormat, frameCapacity: UInt32(source.length)) else { throw HiError.limit }
        try source.read(into: buffer)
        guard let samples = buffer.int16ChannelData?[0], buffer.frameLength > 0 else { throw HiError.invalidResponse }
        return wav(Data(bytes: samples, count: Int(buffer.frameLength) * 2), sampleRate: 16000)
    }
}

@MainActor @Observable final class EnterpriseAudio {
    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var work: Task<Void, Never>?
    private var epoch = UUID()
    private var draftID = ""
    private var owner = UUID()
    private var original = ""
    var recording: Bool { recorder != nil }
    var active: Bool { recording || player != nil || work != nil }
    func stop() {
        epoch = UUID()
        work?.cancel(); work = nil
        player?.stop(); player = nil
        recorder?.stop(); recorder?.deleteRecording(); recorder = nil
        if !draftID.isEmpty { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        draftID = ""; original = ""
    }

    func record(_ app: AppStore) {
        guard !active, app.serviceEnabled("asr") else { return }
        let id = epoch
        draftID = app.currentID; owner = app.generation; original = app.draft.text
        work = Task {
            do {
                guard await AVAudioApplication.requestRecordPermission() else { throw HiError.refused }
                guard epoch == id, owner == app.generation, app.currentID == draftID, app.serviceEnabled("asr") else { if epoch == id { stop() }; return }
                let audio = AVAudioSession.sharedInstance()
                try audio.setCategory(.record, mode: .measurement); try audio.setActive(true)
                let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".wav")
                let recorder = try AVAudioRecorder(url: url, settings: [AVFormatIDKey: Int(kAudioFormatLinearPCM),
                    AVSampleRateKey: 16000, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16,
                    AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false])
                self.recorder = recorder
                guard recorder.record(forDuration: 119) else { throw HiError.unsupported }
                try await Task.sleep(for: .seconds(120))
                if epoch == id { finish(app) }
            } catch { if epoch == id { stop(); app.error = HiError.message(error) } }
        }
    }

    func finish(_ app: AppStore) {
        guard let recorder, owner == app.generation, app.currentID == draftID, app.serviceEnabled("asr") else { stop(); return }
        recorder.stop(); self.recorder = nil
        work?.cancel(); epoch = UUID()
        let id = epoch, api = app.api
        work = Task {
            defer { recorder.deleteRecording(); if epoch == id { stop() } }
            do {
                let wav = try VoiceContainer.recording(recorder.url)
                let result = try await app.authorized { try await api.audio($0, recording: wav) }
                struct Transcript: Decodable { let text: String }
                let value = try JSONDecoder().decode(Transcript.self, from: result).text
                guard epoch == id, app.currentID == draftID, owner == app.generation, app.serviceEnabled("asr") else { return }
                guard app.draft.text == original else { throw HiError.interrupted }
                app.draft.text = original + value
            } catch { if epoch == id { app.error = HiError.message(error) } }
        }
    }

    func read(_ text: String, app: AppStore) {
        guard app.serviceEnabled("tts"), !active else { return }
        let id = epoch, api = app.api
        owner = app.generation; draftID = app.currentID
        work = Task {
            defer { if epoch == id { stop() } }
            do {
                let pcm = try await app.authorized { try await api.audio($0, text: text) }
                guard epoch == id, owner == app.generation, draftID == app.currentID, app.serviceEnabled("tts") else { return }
                let audio = AVAudioSession.sharedInstance()
                try audio.setCategory(.playback, mode: .spokenAudio); try audio.setActive(true)
                let output = try AVAudioPlayer(data: VoiceContainer.wav(pcm, sampleRate: 24000))
                player = output
                guard output.play() else { throw HiError.unsupported }
                try await Task.sleep(for: .seconds(output.duration + 0.1))
            } catch { if epoch == id { app.error = HiError.message(error) } }
        }
    }
}
