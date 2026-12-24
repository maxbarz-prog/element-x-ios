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
    
    /// Username
    static var usernameTitle: String {
        L10n.tr("Freeway", "freeway_username_title")
    }
    
    /// Change username
    static var usernameChangeTitle: String {
        L10n.tr("Freeway", "freeway_username_change_title")
    }
    
    /// People can find and add you by your username. Use 3–20 letters, numbers, dots or underscores.
    static var usernameFooter: String {
        L10n.tr("Freeway", "freeway_username_footer")
    }
    
    /// Use 3–20 letters, numbers, dots or underscores, starting with a letter.
    static var usernameInvalid: String {
        L10n.tr("Freeway", "freeway_username_invalid")
    }
    
    /// That username isn't available.
    static var usernameTaken: String {
        L10n.tr("Freeway", "freeway_username_taken")
    }
    
    /// Delete your Freeway account?
    static var deleteAccountConfirmTitle: String {
        L10n.tr("Freeway", "freeway_delete_account_confirm_title")
    }
    
    /// This can't be undone. Your account and your messages will be deleted, and you'll be signed out.
    static var deleteAccountConfirmMessage: String {
        L10n.tr("Freeway", "freeway_delete_account_confirm_message")
    }
    
    /// Deleted account
    static var deletedAccount: String {
        L10n.tr("Freeway", "freeway_deleted_account")
    }
    
    /// Sign out
    static var signOut: String {
        L10n.tr("Freeway", "freeway_sign_out")
    }
    
    /// Sign out of Freeway?
    static var signOutConfirmTitle: String {
        L10n.tr("Freeway", "freeway_sign_out_confirm_title")
    }
    
    /// By continuing, you agree to Freeway's Terms and Privacy Policy, including AI translation of your messages. (Markdown, with links.)
    static var onboardingAgreement: String {
        L10n.tr("Freeway", "freeway_onboarding_agreement")
    }
    
    /// Translation
    static var translationTitle: String {
        L10n.tr("Freeway", "freeway_translation_title")
    }
    
    /// Language
    static var translationLanguage: String {
        L10n.tr("Freeway", "freeway_translation_language")
    }
    
    /// Phone language
    static var translationLanguageAutomatic: String {
        L10n.tr("Freeway", "freeway_translation_language_automatic")
    }
    
    /// Translation style
    static var translationEngine: String {
        L10n.tr("Freeway", "freeway_translation_engine")
    }
    
    /// Natural
    static var translationEngineNatural: String {
        L10n.tr("Freeway", "freeway_translation_engine_natural")
    }
    
    /// Standard
    static var translationEngineStandard: String {
        L10n.tr("Freeway", "freeway_translation_engine_standard")
    }
    
    /// Translating…
    static var translationInProgress: String {
        L10n.tr("Freeway", "freeway_translation_in_progress")
    }
    
    /// Show original
    static var translationShowOriginal: String {
        L10n.tr("Freeway", "freeway_translation_show_original")
    }
    
    /// Show translation
    static var translationShowTranslation: String {
        L10n.tr("Freeway", "freeway_translation_show_translation")
    }
    
    /// Read
    static var messageRead: String {
        L10n.tr("Freeway", "freeway_message_read")
    }
    
    /// New group
    static var startChatNewGroup: String {
        L10n.tr("Freeway", "freeway_start_chat_new_group")
    }
    
    /// Copy link
    static var contactLinkCopy: String {
        L10n.tr("Freeway", "freeway_contact_link_copy")
    }
    
    /// Copied
    static var contactLinkCopied: String {
        L10n.tr("Freeway", "freeway_contact_link_copied")
    }
    
    /// Paste a link
    static var contactLinkPaste: String {
        L10n.tr("Freeway", "freeway_contact_link_paste")
    }
    
    /// My QR code
    static var contactQRCodeShowTitle: String {
        L10n.tr("Freeway", "freeway_contact_qr_show_title")
    }
    
    /// Let someone scan this code to start chatting with you.
    static var contactQRCodeShowMessage: String {
        L10n.tr("Freeway", "freeway_contact_qr_show_message")
    }
    
    /// Scan QR code
    static var contactQRCodeScanTitle: String {
        L10n.tr("Freeway", "freeway_contact_qr_scan_title")
    }
    
    /// Point the camera at someone's Freeway QR code.
    static var contactQRCodeScanMessage: String {
        L10n.tr("Freeway", "freeway_contact_qr_scan_message")
    }
    
    /// That isn't a Freeway QR code.
    static var contactQRCodeInvalid: String {
        L10n.tr("Freeway", "freeway_contact_qr_invalid")
    }
    
    /// Allow camera access in Settings to scan QR codes.
    static var contactQRCodeCameraDenied: String {
        L10n.tr("Freeway", "freeway_contact_qr_camera_denied")
    }
    
    /// This sign-in option isn't set up yet.
    static var onboardingProviderUnavailable: String {
        L10n.tr("Freeway", "freeway_onboarding_provider_unavailable")
    }
    
    /// Phone number sign-in is coming soon.
    static var onboardingPhoneUnavailable: String {
        L10n.tr("Freeway", "freeway_onboarding_phone_unavailable")
    }
    
    /// Tidying…
    static var dictationTidying: String {
        L10n.tr("Freeway", "freeway_dictation_tidying")
    }
    
    /// Dictate message
    static var a11yDictateMessage: String {
        L10n.tr("Freeway", "freeway_a11y_dictate_message")
    }
    
    /// Stop dictation
    static var a11yStopDictation: String {
        L10n.tr("Freeway", "freeway_a11y_stop_dictation")
    }

    /// Location
    static var locationTitle: String {
        L10n.tr("Freeway", "freeway_location_title")
    }

    /// Share your current location?
    static var locationShareTitle: String {
        L10n.tr("Freeway", "freeway_location_share_title")
    }

    /// Finding your location…
    static var locationFinding: String {
        L10n.tr("Freeway", "freeway_location_finding")
    }

    /// Accurate to about %1$@
    static func locationAccuracy(_ distance: String) -> String {
        L10n.tr("Freeway", "freeway_location_accuracy", distance)
    }
}
