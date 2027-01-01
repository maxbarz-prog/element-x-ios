//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

/// The subtle doodle pattern behind the messages of a chat, repeated from the top-left corner.
struct FreewayChatBackgroundView: View {
    @Environment(\.colorScheme) private var colorScheme
    
    var body: some View {
        let style = colorScheme == .dark ? FreewayChatBackground.shared.dark : FreewayChatBackground.shared.light
        
        style.base
            .overlay {
                tile(for: style)
                    .resizable(resizingMode: .tile)
                    .opacity(style.opacity)
            }
            .accessibilityHidden(true)
    }
    
    private func tile(for style: FreewayChatBackground.Style) -> Image {
        if let tile = style.tile {
            Image(uiImage: tile)
        } else {
            Image(asset: Asset.Images.chatBackgroundTile)
        }
    }
}

// MARK: - Previews

struct FreewayChatBackgroundView_Previews: PreviewProvider {
    static var previews: some View {
        FreewayChatBackgroundView()
            .ignoresSafeArea()
            .previewDisplayName("Light")
        
        FreewayChatBackgroundView()
            .ignoresSafeArea()
            .preferredColorScheme(.dark)
            .previewDisplayName("Dark")
    }
}
