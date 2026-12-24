//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE files in the repository root for full details.
//

import AVFoundation
import Speech
import SwiftUI

/// Where the composer's dictation is, which decides what its microphone button shows.
enum FreewayDictationState: Equatable {
    /// The phone can't recognise speech in its language, so there is no microphone button.
    case unavailable
    case idle
    case listening
    /// The transcript is being tidied up by the Freeway service.
    case tidying
}

/// Speech-to-text for the message composer, in the phone's language, on the phone itself when it can.
final class FreewayDictation {
    /// A message in the chat, given to the tidying service so it can match names, terms and tone.
    nonisolated struct ContextMessage: Encodable {
        let sender: String
        let text: String
    }

    private nonisolated struct TidyRequestBody: Encodable {
        let text: String
        let language: String
        let context: [ContextMessage]
    }

    private nonisolated struct TidyResponseBody: Decodable {
        let text: String
    }

    private static let tidyURL = URL(string: "https://chat.freewaychat.com/translate/v1/tidy")

    /// Receives everything heard so far, each time it changes.
    var onTranscript: ((String) -> Void)?
    /// Called when listening stops by itself, e.g. because the recogniser gave up.
    var onEnded: (() -> Void)?

    private(set) var transcript = ""

    private let recognizer: SFSpeechRecognizer?
    private var audioEngine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var isListening = false

    init() {
        recognizer = Self.makeRecognizer()
    }

    /// Whether the phone can recognise speech in its language right now.
    var isAvailable: Bool {
        recognizer?.isAvailable ?? false
    }

    /// The recognised language as a BCP-47 code, e.g. `en-GB`.
    var language: String {
        guard let recognizer else { return FreewayTranslationSettings.deviceLanguage }
        return recognizer.locale.identifier.replacingOccurrences(of: "_", with: "-")
    }

    /// Asks for speech recognition and microphone access, the first time only.
    func requestPermissions() async -> Bool {
        guard await Self.requestSpeechAuthorization() else { return false }
        return await Self.requestMicrophonePermission()
    }

    /// Starts listening. Returns `false` when listening couldn't start.
    func start() -> Bool {
        guard !isListening, let recognizer, recognizer.isAvailable else { return false }
        transcript = ""

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        // On the phone when it can, so what the user says stays on their phone.
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition

        let audioEngine = AVAudioEngine()
        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.record, mode: .measurement, options: [.duckOthers])
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)

            let inputNode = audioEngine.inputNode
            let format = inputNode.outputFormat(forBus: 0)
            // With no input route the format is invalid, and installing a tap would crash.
            guard format.sampleRate > 0, format.channelCount > 0 else {
                MXLog.error("Dictation: invalid input audio format.")
                try? audioSession.setActive(false, options: .notifyOthersOnDeactivation)
                return false
            }
            Self.installTap(on: inputNode, format: format, feeding: AudioFeed(request: request))
            audioEngine.prepare()
            try audioEngine.start()
        } catch {
            MXLog.error("Dictation: failed to start audio: \(error)")
            audioEngine.inputNode.removeTap(onBus: 0)
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            return false
        }

        self.audioEngine = audioEngine
        self.request = request
        isListening = true
        task = Self.recognitionTask(recognizer: recognizer, request: request) { [weak self] text, isFinal, failed in
            Task { @MainActor [weak self] in
                self?.handleResult(text: text, isFinal: isFinal, failed: failed)
            }
        }
        return true
    }

    /// Stops listening and returns everything heard.
    @discardableResult
    func stop() -> String {
        guard isListening else { return transcript }
        isListening = false
        task?.cancel()
        task = nil
        request?.endAudio()
        request = nil
        if let audioEngine {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        audioEngine = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        return transcript
    }

    /// Asks the Freeway service to turn a raw transcript into a well-written message, using the chat's recent messages, oldest first.
    /// Returns `nil` when the service can't help in time; the caller then keeps the transcript.
    func tidy(_ text: String, context: [ContextMessage]) async -> String? {
        guard let url = Self.tidyURL, let accessToken = FreewayTranslator.shared.accessToken else { return nil }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 8
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        do {
            request.httpBody = try JSONEncoder().encode(TidyRequestBody(text: text, language: language, context: Array(context.suffix(5))))
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                MXLog.error("Dictation: the tidying service returned an error.")
                return nil
            }
            let tidied = try JSONDecoder().decode(TidyResponseBody.self, from: data).text
            return tidied.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : tidied
        } catch {
            MXLog.error("Dictation: tidying failed: \(error)")
            return nil
        }
    }

    // MARK: - Private

    private func handleResult(text: String?, isFinal: Bool, failed: Bool) {
        guard isListening else { return }
        if let text, !text.isEmpty {
            transcript = text
            onTranscript?(transcript)
        }
        if isFinal || failed {
            stop()
            onEnded?()
        }
    }

    /// The recogniser for the phone's language, or `nil` when the phone can't recognise speech in it.
    private static func makeRecognizer() -> SFSpeechRecognizer? {
        let preferred = Locale(identifier: Locale.preferredLanguages.first ?? Locale.current.identifier)
        guard let languageCode = preferred.language.languageCode?.identifier else { return nil }
        let region = preferred.region?.identifier ?? Locale.current.region?.identifier

        let candidates = SFSpeechRecognizer.supportedLocales()
            .filter { $0.language.languageCode?.identifier == languageCode }
            .sorted { $0.identifier < $1.identifier }
        guard let locale = candidates.first(where: { $0.region?.identifier == region }) ?? candidates.first else { return nil }
        return SFSpeechRecognizer(locale: locale)
    }

    // These run outside the main actor: the system calls their closures on its own threads.

    private nonisolated static func requestSpeechAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    private nonisolated static func requestMicrophonePermission() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    private nonisolated static func installTap(on inputNode: AVAudioInputNode, format: AVAudioFormat, feeding feed: AudioFeed) {
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            feed.request.append(buffer)
        }
    }

    private nonisolated static func recognitionTask(recognizer: SFSpeechRecognizer,
                                                    request: SFSpeechAudioBufferRecognitionRequest,
                                                    update: @escaping @Sendable (String?, Bool, Bool) -> Void) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            update(result?.bestTranscription.formattedString, result?.isFinal ?? false, error != nil)
        }
    }
}

/// Hands the microphone's audio to the recogniser from the audio thread.
private nonisolated final class AudioFeed: @unchecked Sendable {
    let request: SFSpeechAudioBufferRecognitionRequest

    init(request: SFSpeechAudioBufferRecognitionRequest) {
        self.request = request
    }
}
