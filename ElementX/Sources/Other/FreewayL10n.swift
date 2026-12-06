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
    
    /// Continue with Apple
    static var onboardingContinueWithApple: String {
        L10n.tr("Freeway", "freeway_onboarding_continue_with_apple")
    }
    
    /// Continue with Google
    static var onboardingContinueWithGoogle: String {
        L10n.tr("Freeway", "freeway_onboarding_continue_with_google")
    }
    
    /// Continue with phone number
    static var onboardingContinueWithPhone: String {
        L10n.tr("Freeway", "freeway_onboarding_continue_with_phone")
    }
    
    /// Sign in with a password
    static var onboardingSignInWithPassword: String {
        L10n.tr("Freeway", "freeway_onboarding_sign_in_with_password")
    }
    
    /// Phone number sign-in is coming soon.
    static var onboardingPhoneUnavailable: String {
        L10n.tr("Freeway", "freeway_onboarding_phone_unavailable")
    }
}
