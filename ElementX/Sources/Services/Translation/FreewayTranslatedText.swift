//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

/// Shows someone else's message in the reader's language wherever its text appears outside its own bubble
/// (reply quotes, the pinned banner, the message menu, thread summaries), following the timeline's rules:
/// a message in another language is never shown as written while its translation is on the way.
struct FreewayTranslatedText<Content: View>: View {
    @AppStorage(FreewayTranslationSettings.languageKey) private var storedLanguage = FreewayTranslationSettings.automaticLanguage
    @AppStorage(FreewayTranslationSettings.engineKey) private var engine = FreewayTranslationEngine.standard.rawValue
    
    private let text: String
    private let isIncoming: Bool
    private let content: (String?) -> Content
    
    private var targetLanguage: String {
        FreewayTranslationSettings.targetLanguage(stored: storedLanguage)
    }
    
    private var replacementText: String? {
        guard isIncoming else { return nil }
        switch FreewayTranslator.shared.display(for: text, into: targetLanguage, engine: engine) {
        case .original:
            return nil
        case .translated(let translation):
            return translation.text
        case .pending:
            return FreewayL10n.translationInProgress
        }
    }
    
    /// - Parameters:
    ///   - text: The message's plain text, as sent.
    ///   - isIncoming: Whether someone else sent it; the user's own messages are never translated.
    ///   - content: Builds the view from the text to show instead of the original (a translation or "Translating…"),
    ///     or from `nil` when the original should be shown as usual.
    init(_ text: String, isIncoming: Bool, @ViewBuilder content: @escaping (String?) -> Content) {
        self.text = text
        self.isIncoming = isIncoming
        self.content = content
    }
    
    var body: some View {
        content(replacementText)
            .task(id: "\(isIncoming)|\(targetLanguage)|\(engine)|\(text)") { await loadTranslation() }
    }
    
    private func loadTranslation() async {
        guard isIncoming,
              FreewayTranslator.isTranslatable(text),
              FreewayTranslator.isForeign(text, to: targetLanguage) != false else { return }
        
        // Retried like the timeline does, so a brief outage doesn't leave the text untranslated.
        for _ in 0..<6 {
            let translation = await FreewayTranslator.shared.translate(text, into: targetLanguage, engine: engine)
            if translation != nil || Task.isCancelled { return }
            try? await Task.sleep(for: .seconds(31))
        }
    }
}
