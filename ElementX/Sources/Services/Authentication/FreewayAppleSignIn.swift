//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE files in the repository root for full details.
//

import AuthenticationServices
import SwiftUI

/// What Apple returned from a successful sign-in.
nonisolated struct FreewayAppleCredential {
    /// The signed identity token that the Freeway sign-in service verifies.
    let identityToken: String
    /// The person's name. Apple only supplies it the first time someone signs in to the app.
    let displayName: String?
}

/// Presents the system Sign in with Apple sheet.
final class FreewayAppleSignIn: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    private var continuation: CheckedContinuation<FreewayAppleCredential?, Never>?
    private var window: UIWindow?
    
    /// Returns `nil` when the user cancels or Apple reports an error.
    func signIn(presentedIn window: UIWindow) async -> FreewayAppleCredential? {
        self.window = window
        
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.fullName]
        
        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        controller.presentationContextProvider = self
        
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            controller.performRequests()
        }
    }
    
    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        guard let appleCredential = authorization.credential as? ASAuthorizationAppleIDCredential,
              let tokenData = appleCredential.identityToken,
              let identityToken = String(data: tokenData, encoding: .utf8) else {
            finish(with: nil)
            return
        }
        
        let name = appleCredential.fullName.map { PersonNameComponentsFormatter.localizedString(from: $0, style: .default) }
        finish(with: FreewayAppleCredential(identityToken: identityToken,
                                            displayName: name?.isEmpty == false ? name : nil))
    }
    
    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        MXLog.info("Sign in with Apple didn't complete: \(error)")
        finish(with: nil)
    }
    
    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        window ?? ASPresentationAnchor()
    }
    
    private func finish(with credential: FreewayAppleCredential?) {
        continuation?.resume(returning: credential)
        continuation = nil
    }
}

/// Talks to the Freeway sign-in service, which swaps a provider's identity token for a chat server login token.
nonisolated enum FreewaySignInClient {
    private struct RequestBody: Encodable {
        let provider: String
        let idToken: String
        /// Apple only gives the person's name to the app, so it's passed on for their automatic username.
        let displayName: String?
        
        enum CodingKeys: String, CodingKey {
            case provider
            case idToken = "id_token"
            case displayName = "display_name"
        }
    }
    
    private struct ResponseBody: Decodable {
        let loginToken: String
        
        enum CodingKeys: String, CodingKey {
            case loginToken = "login_token"
        }
    }
    
    private static let serviceURL = URL(string: "https://chat.freewaychat.com/signin/v1/signin")
    
    /// Returns `nil` when the service rejects the token or can't be reached.
    static func loginToken(provider: String, identityToken: String, displayName: String? = nil) async -> String? {
        guard let serviceURL else { return nil }
        
        var request = URLRequest(url: serviceURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        
        do {
            request.httpBody = try JSONEncoder().encode(RequestBody(provider: provider, idToken: identityToken, displayName: displayName))
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                MXLog.error("The sign-in service rejected the request.")
                return nil
            }
            return try JSONDecoder().decode(ResponseBody.self, from: data).loginToken
        } catch {
            MXLog.error("The sign-in service request failed: \(error)")
            return nil
        }
    }
}
