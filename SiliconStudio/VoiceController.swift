import Foundation
import Speech
import AVFoundation

// MARK: - Conversational voice co-pilot ("Hey Silli" mode)

/// Speech-to-text via SFSpeechRecognizer + spoken replies via
/// AVSpeechSynthesizer. Requires NSSpeechRecognitionUsageDescription and
/// NSMicrophoneUsageDescription in Info.plist.
@MainActor
final class VoiceController: ObservableObject {
    @Published var isListening = false
    @Published var transcript = ""
    @Published var status = "Tap mic to speak"

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private let audioEngine = AVAudioEngine()
    private let speaker = AVSpeechSynthesizer()

    /// Request permissions once.
    func requestPermissions() async -> Bool {
        let speech = await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { cont.resume(returning: $0) }
        }
        guard speech == .authorized else {
            status = "Speech recognition denied in System Settings"
            return false
        }
        return await AVAudioApplication.requestRecordPermission()
    }

    func toggle() async {
        if isListening { stop(); return }
        guard await requestPermissions() else { return }
        guard let recognizer, recognizer.isAvailable else {
            status = "Speech recognizer unavailable"
            return
        }
        start()
    }

    private func start() {
        guard let recognizer else { return }
        stopTask()
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        request = req
        let input = audioEngine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buf, _ in
            self.request?.append(buf)
        }
        task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            guard let self else { return }
            if let r = result {
                Task { @MainActor in
                    self.transcript = r.bestTranscription.formattedString
                    if r.isFinal { self.finishUtterance() }
                }
            }
            if error != nil { Task { @MainActor in self.stop() } }
        }
        do {
            try audioEngine.start()
            isListening = true
            status = "Listening…"
        } catch {
            status = "Mic error: \(error.localizedDescription)"
        }
    }

    /// Called when an utterance finalizes — hands transcript to caller.
    var onUtterance: ((String) -> Void)?

    private func finishUtterance() {
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        stop()
        if !text.isEmpty { onUtterance?(text) }
    }

    private func stopTask() {
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil; task = nil
    }

    func stop() {
        stopTask()
        isListening = false
        status = "Tap mic to speak"
    }

    /// Speak an engineering reply.
    func speak(_ text: String) {
        guard !text.isEmpty else { return }
        let u = AVSpeechUtterance(string: text)
        u.rate = AVSpeechUtteranceDefaultSpeechRate
        u.voice = AVSpeechSynthesisVoice(language: "en-US")
        speaker.speak(u)
    }
}
