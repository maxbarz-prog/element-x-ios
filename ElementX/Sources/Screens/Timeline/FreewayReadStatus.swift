//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE files in the repository root for full details.
//

import Foundation

extension TimelineViewState {
    /// Whether someone else has seen one of the user's own messages: they have a read receipt on it or on
    /// anything after it, or they have sent something since.
    func isReadByOthers(_ timelineItem: EventBasedTimelineItemProtocol) -> Bool {
        guard timelineItem.isOutgoing else { return false }
        
        let itemViewStates = timelineState.itemViewStates
        guard let index = itemViewStates.firstIndex(where: { $0.identifier == timelineItem.id }) else { return false }
        
        return itemViewStates[index...].contains { viewState in
            guard let eventItem = viewState.type.eventItem else { return false }
            return !eventItem.isOutgoing || eventItem.properties.orderedReadReceipts.contains { $0.userID != ownUserID }
        }
    }
}
