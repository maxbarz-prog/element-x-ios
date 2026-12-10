//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE files in the repository root for full details.
//

import AuthenticationServices
import SwiftUI

/// What the Freeway sign-in service returned after a successful Google sign-in.
nonisolated struct FreewayGoogleCredential {
    /// A short-lived token that logs in to the chat server.
    let loginToken: String
    /// The person's name from their Google account, if Google shared it.
    let displayName: String?
}

/// Signs in with Google through the Freeway sign-in service's web page.
///
/// The service runs the Google flow and sends the browser back to
/// `com.freewaychat.ios:/signin-callback?state=…&login_token=…&display_name=…`,
/// so the Google set-up lives on the server and the app holds no Google keys.
final class FreewayGoogleSignIn: NSObject, ASWebAuthenticationPresentationContextProviding {
    private static let startURL = URL(string: "https://chat.freewaychat.com/signin/v1/google/start")
    private static let callbackScheme = "com.freewaychat.ios"
    private static let callbackURL = "com.freewaychat.ios:/signin-callback"

    private var window: UIWindow?
    private var session: ASWebAuthenticationSession?

    /// How a Google sign-in attempt ended.
    enum Outcome {
        case signedIn(FreewayGoogleCredential)
        /// The user closed the sheet; nothing to report.
        case cancelled
        case failed
    }
    
    func signIn(presentedIn window: UIWindow) async -> Outcome {
        self.window = window

        let state = UUID().uuidString
        guard let startURL = Self.startURL,
              var components = URLComponents(url: startURL, resolvingAgainstBaseURL: false) else {
            return .failed
        }
        components.queryItems = [URLQueryItem(name: "state", value: state),
                                 URLQueryItem(name: "redirect_uri", value: Self.callbackURL)]
        guard let url = components.url else { return .failed }

        let (callback, error): (URL?, Error?) = await withCheckedContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callback: .customScheme(Self.callbackScheme)) { url, error in
                continuation.resume(returning: (url, error))
            }
            // Shares the browser's cookies, so someone already signed in to Google only has to pick their account.
            session.prefersEphemeralWebBrowserSession = false
            session.presentationContextProvider = self
            self.session = session
            session.start()
        }
        session = nil

        guard let callback else {
            if let error, (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin {
                return .cancelled
            }
            MXLog.error("Google sign-in didn't complete: \(String(describing: error))")
            return .failed
        }
        guard let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems else {
            return .failed
        }
        let value = { (name: String) in items.first { $0.name == name }?.value }

        guard value("state") == state, let loginToken = value("login_token"), !loginToken.isEmpty else {
            MXLog.error("The Google sign-in callback was missing its token or didn't match the request.")
            return .failed
        }
        let displayName = value("display_name")
        return .signedIn(FreewayGoogleCredential(loginToken: loginToken,
                                                 displayName: displayName?.isEmpty == false ? displayName : nil))
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        window ?? ASPresentationAnchor()
    }
}
