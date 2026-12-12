//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE files in the repository root for full details.
//

import Foundation

/// Deletes the signed-in account through the Freeway sign-in service.
///
/// Accounts made with Apple or Google have no password, so the chat server's own deletion (which asks for
/// one) can't be used. The service checks the access token and deletes that account.
enum FreewayAccountDeletion {
    nonisolated enum Failure: Error, CustomStringConvertible {
        case notSignedIn
        case serverRefused(status: Int)
        case unreachable
        
        var description: String {
            switch self {
            case .notSignedIn: "not signed in"
            case .serverRefused(let status): "the server answered \(status)"
            case .unreachable: "the server couldn't be reached"
            }
        }
    }
    
    private static let url = URL(string: "https://chat.freewaychat.com/signin/v1/account/delete")
    
    private nonisolated struct Body: Encodable {
        let erase: Bool
    }
    
    static func deleteAccount(eraseData: Bool) async -> Result<Void, Failure> {
        guard let url, let accessToken = FreewayTranslator.shared.accessToken else {
            return .failure(.notSignedIn)
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.httpBody = try? JSONEncoder().encode(Body(erase: eraseData))
        
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            return status == 200 ? .success(()) : .failure(.serverRefused(status: status))
        } catch {
            MXLog.error("Account deletion request failed: \(error)")
            return .failure(.unreachable)
        }
    }
}
