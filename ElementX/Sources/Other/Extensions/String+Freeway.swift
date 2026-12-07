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
}
