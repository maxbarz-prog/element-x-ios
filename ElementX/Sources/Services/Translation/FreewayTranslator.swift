//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE files in the repository root for full details.
//

import Foundation
import NaturalLanguage
import Observation

/// A message as the reader should see it.
nonisolated struct FreewayTranslation: Equatable, Codable {
    let text: String
    /// The message was already in the reader's language, so it is shown as written.
    let isSameLanguage: Bool
}

/// Which engine the translation service should use.
enum FreewayTranslationEngine: String, CaseIterable {
    case llm
    case standard
    
    var name: String {
        switch self {
        case .llm: FreewayL10n.translationEngineNatural
        case .standard: FreewayL10n.translationEngineStandard
        }
    }
}

/// The user's translation preferences, stored in `UserDefaults` so views can bind to them with `@AppStorage`.
nonisolated enum FreewayTranslationSettings {
    static let languageKey = "freewayTranslationLanguage"
    static let engineKey = "freewayTranslationEngine"
    
    /// Stored when the user wants messages in their phone's language.
    static let automaticLanguage = ""
    
    /// The languages offered in settings, as BCP-47 codes, in English alphabetical order.
    /// The server's AI translator handles any of these; quality is best for the widely written ones.
    static let languages = ["af", "sq", "am", "ar", "hy", "az", "eu", "be", "bn", "bs", "bg", "my", "yue", "ca",
                            "zh-Hans", "zh-Hant", "hr", "cs", "da", "nl", "en", "et", "fil", "fi", "fr", "gl", "ka",
                            "de", "el", "gu", "ha", "he", "hi", "hu", "is", "ig", "id", "ga", "it", "ja", "kn", "kk",
                            "km", "ko", "ky", "lo", "lv", "lt", "mk", "ms", "ml", "mt", "mr", "mn", "ne", "nb", "ps",
                            "fa", "pl", "pt", "pa", "ro", "ru", "sr", "si", "sk", "sl", "so", "es", "sw", "sv", "tg",
                            "ta", "te", "th", "tr", "tk", "uk", "ur", "uz", "vi", "cy", "xh", "yo", "zu"]
    
    static var deviceLanguage: String {
        Locale.preferredLanguages.first ?? "en"
    }
    
    static func targetLanguage(stored: String) -> String {
        stored == automaticLanguage ? deviceLanguage : stored
    }
    
    /// A language's name written in that language, e.g. `ไทย`.
    static func name(for language: String) -> String {
        Locale(identifier: language).localizedString(forIdentifier: language)?.localizedCapitalized ?? language
    }
    
    /// The language's name with the flag of the country most associated with it, e.g. `🇹🇭 ไทย`, so it's easy to spot in a long list.
    static func flaggedName(for language: String) -> String {
        guard let region = flagRegions[language] else { return name(for: language) }
        // Each letter of the country code becomes its "regional indicator" symbol; two of them make the flag.
        var flag = String.UnicodeScalarView()
        for letter in region.unicodeScalars {
            if let indicator = UnicodeScalar(127_397 + letter.value) {
                flag.append(indicator)
            }
        }
        return "\(String(flag)) \(name(for: language))"
    }
    
    /// The country whose flag stands for each language (a language spoken in many countries gets its best-known one).
    private static let flagRegions = [
        "af": "ZA", "sq": "AL", "am": "ET", "ar": "SA", "hy": "AM", "az": "AZ", "eu": "ES", "be": "BY", "bn": "BD",
        "bs": "BA", "bg": "BG", "my": "MM", "yue": "HK", "ca": "AD", "zh-Hans": "CN", "zh-Hant": "TW", "hr": "HR",
        "cs": "CZ", "da": "DK", "nl": "NL", "en": "GB", "et": "EE", "fil": "PH", "fi": "FI", "fr": "FR", "gl": "ES",
        "ka": "GE", "de": "DE", "el": "GR", "gu": "IN", "ha": "NG", "he": "IL", "hi": "IN", "hu": "HU", "is": "IS",
        "ig": "NG", "id": "ID", "ga": "IE", "it": "IT", "ja": "JP", "kn": "IN", "kk": "KZ", "km": "KH", "ko": "KR",
        "ky": "KG", "lo": "LA", "lv": "LV", "lt": "LT", "mk": "MK", "ms": "MY", "ml": "IN", "mt": "MT", "mr": "IN",
        "mn": "MN", "ne": "NP", "nb": "NO", "ps": "AF", "fa": "IR", "pl": "PL", "pt": "BR", "pa": "IN", "ro": "RO",
        "ru": "RU", "sr": "RS", "si": "LK", "sk": "SK", "sl": "SI", "so": "SO", "es": "ES", "sw": "TZ", "sv": "SE",
        "tg": "TJ", "ta": "IN", "te": "IN", "th": "TH", "tr": "TR", "tk": "TM", "uk": "UA", "ur": "PK", "uz": "UZ",
        "vi": "VN", "cy": "GB", "xh": "ZA", "yo": "NG", "zu": "ZA"
    ]
}

/// Translates incoming messages through the Freeway translation service and remembers the results.
///
/// Views read finished translations straight from here, so a message shows its translation however often its
/// view is rebuilt, and updates the moment a slow translation arrives.
@Observable
final class FreewayTranslator {
    static let shared = FreewayTranslator()
    
    /// The signed-in user's access token, which the service checks against the chat server.
    @ObservationIgnored var accessToken: String? {
        didSet {
            guard accessToken != nil, accessToken != oldValue else { return }
            registerReadingLanguage()
        }
    }
    
    private nonisolated struct Key: Hashable, Codable {
        let text: String
        let language: String
        let engine: String
    }
    
    /// The server picks the translation engine; the app only says what to translate and into which language.
    private nonisolated struct RequestBody: Encodable {
        let text: String
        let target: String
    }
    
    private nonisolated struct ResponseBody: Decodable {
        let translation: String
        let sameLanguage: Bool?
        
        enum CodingKeys: String, CodingKey {
            case translation
            case sameLanguage = "same_language"
        }
    }
    
    private nonisolated struct BatchRequestBody: Encodable {
        let items: [RequestBody]
    }
    
    /// One result per requested item, in the same order; `nil` where that item couldn't be translated.
    private nonisolated struct BatchResponseBody: Decodable {
        let results: [ResponseBody?]
    }
    
    private nonisolated enum BatchOutcome {
        case results([FreewayTranslation?])
        /// The service doesn't offer batches yet, so each message is fetched on its own.
        case unavailable
        case failed
    }
    
    private static let serviceBaseURL = "https://chat.freewaychat.com/translate/v1"
    private static let serviceURL = URL(string: "\(serviceBaseURL)/translate")
    private static let batchServiceURL = URL(string: "\(serviceBaseURL)/translate/batch")
    private static let maximumBatchSize = 50
    private static let batchUnavailableRecheckInterval: TimeInterval = 15 * 60
    
    private nonisolated struct LanguageBody: Encodable {
        let language: String
    }
    
    private nonisolated struct AnnounceBody: Encodable {
        let roomID: String
        let text: String
        
        enum CodingKeys: String, CodingKey {
            case roomID = "room_id"
            case text
        }
    }
    private static let maximumLength = 4000
    private static let retryDelayAfterFailure: TimeInterval = 5
    
    private var cache = [Key: FreewayTranslation]()
    /// Messages whose translation was asked for and couldn't be fetched, so their original is shown meanwhile.
    /// When each failed translation last failed. These show the original instead of waiting, and are retried after a pause.
    private var failedAt = [Key: Date]()
    private static let retryFailedAfter: TimeInterval = 30
    
    /// One saved translation, as written to disk.
    private nonisolated struct StoredEntry: Codable {
        let key: Key
        let translation: FreewayTranslation
    }
    
    /// Translations are kept on the phone so a message is only ever fetched once, even across app launches.
    private static let storeURL = URL.cachesDirectory.appending(path: "FreewayTranslations.json")
    private static let maximumStoredEntries = 5000
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    
    init() {
        guard let data = try? Data(contentsOf: Self.storeURL),
              let entries = try? JSONDecoder().decode([StoredEntry].self, from: data) else { return }
        for entry in entries {
            cache[entry.key] = entry.translation
        }
    }
    @ObservationIgnored private var inFlight = [Key: Task<FreewayTranslation?, Never>]()
    @ObservationIgnored private var lastFailure: Date?
    /// Texts found to be in the reader's language already, so prefetching doesn't run language detection on them again.
    @ObservationIgnored private var knownNative = Set<Key>()
    /// When the service last answered that it has no batch endpoint.
    @ObservationIgnored private var batchUnavailableSince: Date?
    
    /// What a message view should show for an incoming message right now.
    enum Display: Equatable {
        /// The message as written: it is in the reader's language, or no translation can be had.
        case original
        case translated(FreewayTranslation)
        /// The message is in another language and its translation is on the way; the original stays hidden.
        case pending
    }
    
    func display(for text: String, into language: String, engine: String) -> Display {
        let key = Key(text: text, language: language, engine: engine)
        if let translation = cache[key] {
            return translation.isSameLanguage ? .original : .translated(translation)
        }
        if Self.isTranslatable(text), Self.isForeign(text, to: language) == true, failedAt[key] == nil {
            return .pending
        }
        return .original
    }
    
    /// Checked on the phone, with no request: `true` when the text is clearly in another language, `false` when it
    /// is clearly in the reader's, and `nil` when it is too short or mixed to tell.
    nonisolated static func isForeign(_ text: String, to language: String) -> Bool? {
        guard text.count >= 12 else { return nil }
        
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let (detected, confidence) = recognizer.languageHypotheses(withMaximum: 1).first, confidence >= 0.8 else {
            return nil
        }
        return baseLanguage(detected.rawValue) != baseLanguage(language)
    }
    
    private nonisolated static func baseLanguage(_ code: String) -> String {
        code.split(separator: "-").first.map { $0.lowercased() } ?? code.lowercased()
    }
    
    /// A translation fetched earlier, available without waiting.
    func cachedTranslation(of text: String, into language: String, engine: String) -> FreewayTranslation? {
        cache[Key(text: text, language: language, engine: engine)]
    }
    
    /// Returns `nil` when the message doesn't need translating or the service can't be reached; the caller then shows the original.
    func translate(_ text: String, into language: String, engine: String) async -> FreewayTranslation? {
        guard Self.isTranslatable(text) else { return nil }
        
        let key = Key(text: text, language: language, engine: engine)
        if let cached = cache[key] { return cached }
        if let running = inFlight[key] { return await running.value }
        
        // After a failure, messages are shown untranslated for a while instead of each one waiting on a dead service.
        if let lastFailure, Date.now.timeIntervalSince(lastFailure) < Self.retryDelayAfterFailure {
            // Marked as failed too, so the message shows its original instead of "Translating…" until the next attempt.
            failedAt[key] = failedAt[key] ?? .now
            return nil
        }
        if let failed = failedAt[key], Date.now.timeIntervalSince(failed) < Self.retryFailedAfter { return nil }
        
        let task = Task { await request(key) }
        inFlight[key] = task
        let translation = await task.value
        inFlight[key] = nil
        
        if let translation {
            cache[key] = translation
            failedAt[key] = nil
            scheduleSave()
        } else {
            failedAt[key] = .now
            lastFailure = .now
        }
        return translation
    }
    
    /// Fetches translations ahead of time, in the reader's chosen language and engine, so the messages show translated when they appear.
    func prefetch(_ texts: [String]) {
        let defaults = UserDefaults.standard
        let stored = defaults.string(forKey: FreewayTranslationSettings.languageKey) ?? FreewayTranslationSettings.automaticLanguage
        let engine = defaults.string(forKey: FreewayTranslationSettings.engineKey) ?? FreewayTranslationEngine.standard.rawValue
        prefetch(texts, into: FreewayTranslationSettings.targetLanguage(stored: stored), engine: engine)
    }
    
    /// Fetches translations for many messages in as few requests as possible, so they arrive together.
    ///
    /// Texts already translated, on the way, recently failed or not worth translating are skipped. Finished
    /// translations land in the same place as ``translate(_:into:engine:)``'s, and a `translate` call for a text
    /// that is being prefetched waits for the batch instead of asking again. List the most important texts first.
    func prefetch(_ texts: [String], into language: String, engine: String) {
        guard accessToken != nil, Self.batchServiceURL != nil else { return }
        if let batchUnavailableSince, Date.now.timeIntervalSince(batchUnavailableSince) < Self.batchUnavailableRecheckInterval { return }
        if let lastFailure, Date.now.timeIntervalSince(lastFailure) < Self.retryDelayAfterFailure { return }
        
        var keys = [Key]()
        var seen = Set<Key>()
        for text in texts where Self.isTranslatable(text) {
            let key = Key(text: text, language: language, engine: engine)
            guard cache[key] == nil, inFlight[key] == nil, !knownNative.contains(key), seen.insert(key).inserted else { continue }
            if let failed = failedAt[key], Date.now.timeIntervalSince(failed) < Self.retryFailedAfter { continue }
            // Same rule as the views: text clearly in the reader's language is never sent.
            guard Self.isForeign(text, to: language) != false else {
                knownNative.insert(key)
                continue
            }
            keys.append(key)
        }
        
        for start in stride(from: 0, to: keys.count, by: Self.maximumBatchSize) {
            requestBatch(Array(keys[start..<min(start + Self.maximumBatchSize, keys.count)]))
        }
    }
    
    /// Tells the service which language this user reads in, so messages sent to them are translated before they open the chat.
    func registerReadingLanguage() {
        let stored = UserDefaults.standard.string(forKey: FreewayTranslationSettings.languageKey) ?? FreewayTranslationSettings.automaticLanguage
        // The notification extension can't read the app's own defaults, so it gets a copy in the app group's.
        UserDefaults(suiteName: InfoPlistReader.main.appGroupIdentifier)?.set(stored, forKey: FreewayTranslationSettings.languageKey)
        let language = FreewayTranslationSettings.targetLanguage(stored: stored)
        Task { await send(LanguageBody(language: language), to: "language", method: "PUT") }
    }
    
    /// Announces a message the user just sent, so the service can translate it for the chat's other members straight away.
    func announceOutgoingMessage(_ text: String, roomID: String) {
        guard Self.isTranslatable(text) else { return }
        Task { await send(AnnounceBody(roomID: roomID, text: text), to: "announce", method: "POST") }
    }
    
    // MARK: - Private
    
    /// Fire-and-forget requests: nothing in the app depends on their result.
    private func send(_ body: some Encodable & Sendable, to path: String, method: String) async {
        guard let url = URL(string: "\(Self.serviceBaseURL)/\(path)"), let accessToken else { return }
        
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.httpBody = try? JSONEncoder().encode(body)
        _ = try? await URLSession.shared.data(for: request)
    }
    
    /// Sends one batch request and registers each of its texts as in flight until the answer is stored.
    private func requestBatch(_ keys: [Key]) {
        let batch = Task { await requestBatchOutcome(keys) }
        let tasks: [Task<FreewayTranslation?, Never>] = keys.enumerated().map { index, key in
            Task { () -> FreewayTranslation? in
                switch await batch.value {
                case .results(let results):
                    return index < results.count ? results[index] : nil
                case .unavailable:
                    return await request(key)
                case .failed:
                    return nil
                }
            }
        }
        for (key, task) in zip(keys, tasks) {
            inFlight[key] = task
        }
        
        Task {
            var translations = [Key: FreewayTranslation]()
            var failures = [Key]()
            for (key, task) in zip(keys, tasks) {
                if let translation = await task.value {
                    translations[key] = translation
                } else {
                    failures.append(key)
                }
                inFlight[key] = nil
            }
            
            // Stored in one go, so the views waiting on these messages update together.
            if !translations.isEmpty {
                cache.merge(translations) { _, new in new }
                failedAt = failedAt.filter { translations[$0.key] == nil }
                scheduleSave()
            }
            if !failures.isEmpty {
                let now = Date.now
                failedAt.merge(failures.map { ($0, now) }) { _, new in new }
            }
            if case .failed = await batch.value {
                lastFailure = .now
            }
        }
    }
    
    private func requestBatchOutcome(_ keys: [Key]) async -> BatchOutcome {
        guard let url = Self.batchServiceURL, let accessToken else { return .failed }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        // A batch takes longer than one message, but the reader still shouldn't wait on it forever.
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        
        do {
            let items = keys.map { RequestBody(text: $0.text, target: $0.language) }
            request.httpBody = try JSONEncoder().encode(BatchRequestBody(items: items))
            let (data, response) = try await URLSession.shared.data(for: request)
            let statusCode = (response as? HTTPURLResponse)?.statusCode
            if statusCode == 404 {
                MXLog.info("Translation service has no batch endpoint; translating messages one at a time.")
                batchUnavailableSince = .now
                return .unavailable
            }
            guard statusCode == 200 else {
                MXLog.error("Translation service returned an error for a batch.")
                return .failed
            }
            let body = try JSONDecoder().decode(BatchResponseBody.self, from: data)
            return .results(body.results.map { result in
                result.map { FreewayTranslation(text: $0.translation, isSameLanguage: $0.sameLanguage ?? false) }
            })
        } catch {
            MXLog.error("Translation batch request failed: \(error)")
            return .failed
        }
    }
    
    /// Writes the saved translations shortly after the last change, so a burst of new ones costs a single write.
    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            
            let entries = cache.suffix(Self.maximumStoredEntries).map { StoredEntry(key: $0.key, translation: $0.value) }
            let storeURL = Self.storeURL
            await Task.detached(priority: .utility) {
                guard let data = try? JSONEncoder().encode(entries) else { return }
                try? data.write(to: storeURL, options: .atomic)
            }.value
        }
    }
    
    /// Whether there is anything in the text worth sending for translation.
    static func isTranslatable(_ text: String) -> Bool {
        text.count <= maximumLength && text.contains(where: \.isLetter)
    }
    
    private func request(_ key: Key) async -> FreewayTranslation? {
        guard let url = Self.serviceURL, let accessToken else { return nil }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        // Long enough for an engine warming up; any longer and the reader is better off with the original.
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        
        do {
            request.httpBody = try JSONEncoder().encode(RequestBody(text: key.text, target: key.language))
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                MXLog.error("Translation service returned an error.")
                return nil
            }
            let body = try JSONDecoder().decode(ResponseBody.self, from: data)
            return FreewayTranslation(text: body.translation, isSameLanguage: body.sameLanguage ?? false)
        } catch {
            MXLog.error("Translation request failed: \(error)")
            return nil
        }
    }
}
