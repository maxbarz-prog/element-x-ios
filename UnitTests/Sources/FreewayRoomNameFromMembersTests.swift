//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import Testing

struct FreewayRoomNameFromMembersTests {
    @Test
    func fallbackNameIsDetected() {
        #expect(FreewayRoomNameFromMembers.hasFallbackName(displayName: "2 people", rawName: nil, heroCount: 0, activeMembersCount: 2))
        #expect(FreewayRoomNameFromMembers.hasFallbackName(displayName: "6 people", rawName: "", heroCount: 0, activeMembersCount: 6))
    }

    @Test
    func otherNamesAreLeftAlone() {
        // A real name, even one that looks like the fallback.
        #expect(!FreewayRoomNameFromMembers.hasFallbackName(displayName: "2 people", rawName: "2 people", heroCount: 0, activeMembersCount: 2))
        // The engine knows who to name the chat after.
        #expect(!FreewayRoomNameFromMembers.hasFallbackName(displayName: "2 people", rawName: nil, heroCount: 1, activeMembersCount: 2))
        #expect(!FreewayRoomNameFromMembers.hasFallbackName(displayName: "Emma Clark", rawName: nil, heroCount: 0, activeMembersCount: 2))
        #expect(!FreewayRoomNameFromMembers.hasFallbackName(displayName: "Empty Room", rawName: nil, heroCount: 0, activeMembersCount: 1))
        #expect(!FreewayRoomNameFromMembers.hasFallbackName(displayName: nil, rawName: nil, heroCount: 0, activeMembersCount: 2))
        // Big chats are never loaded just for a name.
        #expect(!FreewayRoomNameFromMembers.hasFallbackName(displayName: "40 people", rawName: nil, heroCount: 0, activeMembersCount: 40))
    }

    @Test
    func nameFromMembers() {
        #expect(FreewayRoomNameFromMembers.name(forMemberNames: ["Emma Clark"]) == "Emma Clark")
        #expect(FreewayRoomNameFromMembers.name(forMemberNames: ["Zoe", "Ann"]) == "Ann, Zoe")
        #expect(FreewayRoomNameFromMembers.name(forMemberNames: []) == nil)
        #expect(FreewayRoomNameFromMembers.name(forMemberNames: ["A", "B", "C", "D", "E", "F"]) == nil)
    }

    @Test
    func nameFromProfilesNeverShowsAFullUserID() {
        let heroes = [UserProfile(userID: "@emma:freewaychat.com", displayName: nil)]
        #expect(FreewayRoomNameFromMembers.name(for: heroes) == "emma")
    }
}
