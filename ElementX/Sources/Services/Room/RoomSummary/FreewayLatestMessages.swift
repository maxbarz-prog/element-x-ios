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
    
    /// The signed-in user's ID, to tell their own messages apart: those are shown as written, never translated.
    @ObservationIgnored var ownUserID: String?
    
    private var messages = [String: String]()
    private var ownMessageRoomIDs = Set<String>()
    @ObservationIgnored private var inFlight = Set<String>()
    
    private nonisolated struct MessagesBody: Decodable {
        struct Event: Decodable {
            struct Content: Decodable {
                struct Relation: Decodable {
                    let relType: String?
                    
                    enum CodingKeys: String, CodingKey {
                        case relType = "rel_type"
                    }
                }
                
                let body: String?
                let msgtype: String?
                let relatesTo: Relation?
                
                enum CodingKeys: String, CodingKey {
                    case body
                    case msgtype
                    case relatesTo = "m.relates_to"
                }
            }
            
            let sender: String?
            let content: Content
        }
        
        let chunk: [Event]
    }
    
    private static let homeserverURL = "https://chat.freewaychat.com"
    private static let textTypes: Set<String> = ["m.text", "m.notice", "m.emote"]
    
    /// The text of the last message in the chat, once loaded.
    func message(in roomID: String) -> String? {
        messages[roomID]
    }
    
    /// Whether the user sent the chat's last text message, once loaded.
    func isOwnMessage(in roomID: String) -> Bool {
        ownMessageRoomIDs.contains(roomID)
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
        guard let result = try? await URLSession.shared.data(for: request),
              (result.1 as? HTTPURLResponse)?.statusCode == 200,
              let body = try? JSONDecoder().decode(MessagesBody.self, from: result.0) else {
            return
        }
        // Only text is shown; photos and files keep the notice-free empty preview.
        if let event = body.chunk.first(where: { Self.textTypes.contains($0.content.msgtype ?? "") }), let text = event.content.body {
            if let ownUserID, event.sender == ownUserID {
                ownMessageRoomIDs.insert(roomID)
            } else {
                ownMessageRoomIDs.remove(roomID)
            }
            messages[roomID] = text
        }
    }
    
    /// The newest text messages others sent in the chat, newest first, so their translations can be fetched before it is opened.
    func recentIncomingTexts(in roomID: String, limit: Int, excludingSender ownUserID: String) async -> [String] {
        guard limit > 0,
              let accessToken = FreewayTranslator.shared.accessToken,
              let encodedRoomID = roomID.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
              let filter = #"{"types":["m.room.message"]}"#.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
              let url = URL(string: "\(Self.homeserverURL)/_matrix/client/v3/rooms/\(encodedRoomID)/messages?dir=b&limit=\(limit)&filter=\(filter)") else {
            return []
        }
        
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        guard let result = try? await URLSession.shared.data(for: request),
              (result.1 as? HTTPURLResponse)?.statusCode == 200,
              let body = try? JSONDecoder().decode(MessagesBody.self, from: result.0) else {
            return []
        }
        return body.chunk.compactMap { event in
            // Edits arrive as "* new text" events, which the timeline never shows as written.
            guard event.sender != ownUserID,
                  event.content.relatesTo?.relType != "m.replace",
                  Self.textTypes.contains(event.content.msgtype ?? "") else { return nil }
            return event.content.body
        }
    }
}
