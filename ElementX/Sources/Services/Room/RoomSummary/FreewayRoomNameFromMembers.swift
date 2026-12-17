//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE files in the repository root for full details.
//

import Foundation
import MatrixRustSDK

/// Names small chats after their members when the chat engine could only call them "2 people".
///
/// The engine names a chat without a name after the members the server lists with it (its heroes), or else after
/// the members it has stored. A phone that has just signed in has neither for a chat made on another device, so the
/// chat shows as "2 people" until it's opened. Loading the members fixes the store, but the engine only works the
/// name out again on the chat's next sync update, so Freeway works it out from the stored members in the meantime.
nonisolated enum FreewayRoomNameFromMembers {
    /// The most people a chat can have for Freeway to load its members just to name it.
    static let maximumMemberCount = 6
    /// The most members a chat is named after, as in the chat engine.
    static let maximumNamedMembers = 5
    /// The most chats from the top of the list whose members are loaded at a time.
    static let maximumRoomsToLoad = 20

    /// Whether the chat has the engine's "N people" name, given to a small chat without a name when no member is known.
    static func hasFallbackName(displayName: String?, rawName: String?, heroCount: Int, activeMembersCount: Int) -> Bool {
        guard let displayName,
              rawName?.isEmpty ?? true,
              heroCount == 0,
              (2...maximumMemberCount).contains(activeMembersCount) else {
            return false
        }
        return displayName.range(of: #"^[0-9]+ people$"#, options: .regularExpression) != nil
    }

    /// The chat's name from its other members' names, e.g. "Emma Clark", or nil when there's no one to name it after.
    static func name(forMemberNames names: [String]) -> String? {
        guard !names.isEmpty, names.count <= maximumNamedMembers else { return nil }
        return names.sorted().joined(separator: ", ")
    }

    /// The chat's name from its other members' profiles.
    static func name(for heroes: [UserProfile]) -> String? {
        name(forMemberNames: heroes.map { $0.displayName ?? $0.id.userIDLocalpart })
    }

    /// Everyone in the chat who joined or is invited, other than the user and service accounts.
    static func heroes(from members: [RoomMember], ownUserID: String) -> [UserProfile] {
        members
            .filter { member in
                guard member.userId != ownUserID, !member.isServiceMember else { return false }
                switch member.membership {
                case .join, .invite:
                    return true
                default:
                    return false
                }
            }
            .map { member in
                UserProfile(userID: member.userId,
                            displayName: member.displayName,
                            avatarURL: member.avatarUrl.flatMap(URL.init(string:)),
                            status: .init(rustStatus: member.status, rustCall: member.call))
            }
    }

    /// The other members already stored for the chat, without asking the server.
    static func storedHeroes(of room: Room) async -> [UserProfile] {
        guard let iterator = try? await room.membersNoSync(),
              let members = iterator.nextChunk(chunkSize: iterator.len()) else {
            return []
        }
        return heroes(from: members, ownUserID: room.ownUserId())
    }
}
