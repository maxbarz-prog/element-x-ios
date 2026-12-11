//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

/// The last real message in a chat, for the chat list when the newest event is only a notice such as
/// "You accepted the invite" (which happens when a chat is joined after someone has already written in it).
@Observable
final class FreewayLatestMessages {
    static let shared = FreewayLatestMessages()
    
    private var messages = [String: String]()
    @ObservationIgnored private var inFlight = Set<String>()
    
    private nonisolated struct MessagesBody: Decodable {
        struct Event: Decodable {
            struct Content: Decodable {
                let body: String?
                let msgtype: String?
            }
            
            let content: Content
        }
        
        let chunk: [Event]
    }
    
    private static let homeserverURL = "https://chat.freewaychat.com"
    
    /// The text of the last message in the chat, once loaded.
    func message(in roomID: String) -> String? {
        messages[roomID]
    }
    
    /// Asks the chat server for the chat's last text message.
    func load(roomID: String) async {
        guard messages[roomID] == nil, !inFlight.contains(roomID),
              let accessToken = FreewayTranslator.shared.accessToken,
              let encodedRoomID = roomID.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
              let filter = #"{"types":["m.room.message"]}"#.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
              let url = URL(string: "\(Self.homeserverURL)/_matrix/client/v3/rooms/\(encodedRoomID)/messages?dir=b&limit=5&filter=\(filter)") else {
            return
        }
        inFlight.insert(roomID)
        defer { inFlight.remove(roomID) }
        
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let body = try? JSONDecoder().decode(MessagesBody.self, from: data) else {
            return
        }
        // Only text is shown; photos and files keep the notice-free empty preview.
        let textTypes: Set<String> = ["m.text", "m.notice", "m.emote"]
        if let text = body.chunk.first(where: { textTypes.contains($0.content.msgtype ?? "") })?.content.body {
            messages[roomID] = text
        }
    }
}
