//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE files in the repository root for full details.
//

import Foundation

nonisolated extension String {
    /// The name part of a user ID, e.g. `alice` for `@alice:example.com`. Freeway never shows the full ID.
    var userIDLocalpart: String {
        guard hasPrefix("@"), let colonIndex = firstIndex(of: ":") else { return self }
        return String(self[index(after: startIndex)..<colonIndex])
    }
    
    /// The chat's name as Freeway shows it. When everyone else has left a chat, the chat engine names it
    /// "Empty Room (was …)" with the people who left; Freeway shows their name, or "Deleted account" when only
    /// a user ID is left (a deleted account's name is erased).
    var freewayRoomName: String {
        let prefix = "Empty Room (was "
        guard hasPrefix(prefix), hasSuffix(")") else { return self }
        let former = String(dropFirst(prefix.count).dropLast())
        let looksLikeAnID = former.contains("@") || former.contains(":")
            || former.range(of: #"^u[a-z2-7]{16}$"#, options: .regularExpression) != nil
        return looksLikeAnID || former.isEmpty ? FreewayL10n.deletedAccount : former
    }
}
