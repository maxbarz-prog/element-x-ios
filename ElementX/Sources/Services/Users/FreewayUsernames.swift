//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

/// Freeway's changeable usernames (`max.4821`), kept by the Freeway sign-in service on top of the
/// permanent user ID, which the app never shows. Contact links and QR codes carry the username.
@Observable
final class FreewayUsernames {
    static let shared = FreewayUsernames()

    /// Why a username can't be used.
    enum Problem: String, Error {
        case invalid
        case reserved
        case taken
        /// The service couldn't be reached.
        case unavailable
    }

    /// The signed-in user's username, once loaded.
    private(set) var myUsername: String?

    private static let baseURL = "https://chat.freewaychat.com/signin/v1"

    private nonisolated struct UsernameBody: Codable {
        let username: String
    }

    private nonisolated struct AvailabilityBody: Decodable {
        let available: Bool
        let reason: String?
    }

    private nonisolated struct UserBody: Decodable {
        let username: String
        let userID: String

        enum CodingKeys: String, CodingKey {
            case username
            case userID = "user_id"
        }
    }

    private nonisolated struct SearchBody: Decodable {
        let results: [UserBody]
    }

    /// Loads the signed-in user's username; the service gives them one if they have none yet.
    func refresh() async {
        guard let data = await send("username", method: "GET"),
              let body = try? JSONDecoder().decode(UsernameBody.self, from: data.body),
              data.status == 200 else {
            return
        }
        myUsername = body.username
    }

    /// `nil` when the signed-in user may take this username.
    func problem(with username: String) async -> Problem? {
        let query = username.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? username
        guard let data = await send("username/available?username=\(query)", method: "GET"), data.status == 200,
              let body = try? JSONDecoder().decode(AvailabilityBody.self, from: data.body) else {
            return .unavailable
        }
        return body.available ? nil : Problem(rawValue: body.reason ?? "") ?? .taken
    }

    func change(to username: String) async -> Result<String, Problem> {
        guard let bodyData = try? JSONEncoder().encode(UsernameBody(username: username)),
              let data = await send("username", method: "PUT", body: bodyData) else {
            return .failure(.unavailable)
        }
        if data.status == 200, let body = try? JSONDecoder().decode(UsernameBody.self, from: data.body) {
            myUsername = body.username
            return .success(body.username)
        }
        let reason = (try? JSONSerialization.jsonObject(with: data.body) as? [String: Any])?["detail"] as? String
        return .failure(Problem(rawValue: reason ?? "") ?? .unavailable)
    }

    /// The user ID behind a username, or `nil` if nobody has it.
    func userID(forUsername username: String) async -> String? {
        let name = username.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "@ \n"))
        guard !name.isEmpty,
              let path = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let data = await send("users/\(path)", method: "GET"), data.status == 200 else {
            return nil
        }
        return (try? JSONDecoder().decode(UserBody.self, from: data.body))?.userID
    }

    /// Up to 10 people whose username starts with the text.
    func search(_ text: String) async -> [(username: String, userID: String)] {
        let query = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? text
        guard let data = await send("users?search=\(query)", method: "GET"), data.status == 200,
              let body = try? JSONDecoder().decode(SearchBody.self, from: data.body) else {
            return []
        }
        return body.results.map { ($0.username, $0.userID) }
    }

    /// Contact links carry a username where an old link might carry the user ID's name part:
    /// `@max.4821:freewaychat.com` from a link becomes the real user ID when `max.4821` is someone's username.
    func resolveContactUserID(_ userID: String) async -> String {
        await self.userID(forUsername: userID.userIDLocalpart) ?? userID
    }

    // MARK: - Private

    private func send(_ path: String, method: String, body: Data? = nil) async -> (status: Int, body: Data)? {
        guard let url = URL(string: "\(Self.baseURL)/\(path)"),
              let accessToken = FreewayTranslator.shared.accessToken else {
            return nil
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 15
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
        } catch {
            MXLog.error("Username request failed: \(error)")
            return nil
        }
    }
}
