//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE files in the repository root for full details.
//

import Foundation

/// Freeway's own localised strings, kept in the `Freeway` strings table so they survive syncs of the upstream `Localizable` table.
nonisolated enum FreewayL10n {
    /// Freeway
    static var onboardingTitle: String {
        L10n.tr("Freeway", "freeway_onboarding_title")
    }
    
    /// Chat in your own language.
    static var onboardingMessage: String {
        L10n.tr("Freeway", "freeway_onboarding_message")
    }
}
