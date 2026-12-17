//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE files in the repository root for full details.
//

import Foundation
import NaturalLanguage

/// Translates the text of a notification into the reader's language through the Freeway translation service.
///
/// The extension can't use the app's `FreewayTranslator`, so this is a small copy of its request.
nonisolated enum FreewayNotificationTranslator {
    private struct RequestBody: Encodable {
        let text: String
        let target: String
    }
    
    private struct ResponseBody: Decodable {
        let translation: String
        let sameLanguage: Bool?
        
        enum CodingKeys: String, CodingKey {
            case translation
            case sameLanguage = "same_language"
        }
    }
    
    private static let serviceURL = URL(string: "https://chat.freewaychat.com/translate/v1/translate")
    /// The app copies the user's language choice under this key into the app group's defaults ("" means the phone's language).
    private static let languageKey = "freewayTranslationLanguage"
    private static let maximumLength = 4000
    /// A notification shouldn't wait long: past this the original is shown.
    private static let timeout: TimeInterval = 3
    
    static var targetLanguage: String {
        let stored = UserDefaults(suiteName: InfoPlistReader.main.appGroupIdentifier)?.string(forKey: languageKey) ?? ""
        return stored.isEmpty ? Locale.preferredLanguages.first ?? "en" : stored
    }
    
    /// The text in the reader's language, or `nil` when it's already in it or the service doesn't answer in time.
    static func translate(_ text: String, accessToken: String) async -> String? {
        let language = targetLanguage
        guard let serviceURL,
              text.count <= maximumLength,
              text.contains(where: \.isLetter),
              !isClearlyIn(language, text) else {
            return nil
        }
        
        var request = URLRequest(url: serviceURL)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        
        do {
            request.httpBody = try JSONEncoder().encode(RequestBody(text: text, target: language))
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                MXLog.error("Notification translation returned an error.")
                return nil
            }
            let body = try JSONDecoder().decode(ResponseBody.self, from: data)
            return body.sameLanguage == true ? nil : body.translation
        } catch {
            MXLog.error("Notification translation failed: \(error)")
            return nil
        }
    }
    
    // MARK: - Private
    
    /// Text that is confidently in the reader's language needs no request.
    private static func isClearlyIn(_ language: String, _ text: String) -> Bool {
        guard text.count >= 12 else { return false }
        
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let (detected, confidence) = recognizer.languageHypotheses(withMaximum: 1).first, confidence >= 0.8 else {
            return false
        }
        return baseLanguage(detected.rawValue) == baseLanguage(language)
    }
    
    private static func baseLanguage(_ code: String) -> String {
        code.split(separator: "-").first.map { $0.lowercased() } ?? code.lowercased()
    }
}
