//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

struct LocationRoomTimelineView: View {
    @Environment(\.timelineContext) private var context: TimelineViewModel.Context!
    @Environment(\.openURL) private var openURL
    let timelineItem: LocationRoomTimelineItem
    
    var body: some View {
        if !context.viewState.mapTilerConfiguration.isEnabled, let geoURI = timelineItem.content.geoURI {
            TimelineStyler(timelineItem: timelineItem) {
                FreewayLocationCard(geoURI: geoURI, messageBody: timelineItem.body) { url in
                    openURL(url)
                }
            }
        } else {
            mapTimelineView
        }
    }
    
    private var mapTimelineView: some View {
        TimelineStyler(timelineItem: timelineItem) {
            mainContent
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L10n.commonSharedLocation)
                .onTapGesture {
                    guard context.viewState.mapTilerConfiguration.isEnabled else { return }
                    context.send(viewAction: .mediaTapped(itemID: timelineItem.id))
                }
        }
    }
    
    @ViewBuilder
    private var mainContent: some View {
        if let geoURI = timelineItem.content.geoURI {
            MapLibreStaticMapView(geoURI: geoURI,
                                  mapURLBuilder: context.viewState.mapTilerConfiguration,
                                  mapSize: .init(width: mapAspectRatio * mapMaxHeight, height: mapMaxHeight)) {
                LocationMarkerView(kind: timelineItem.content.kind == .sender ? .staticUser(.init(sender: timelineItem.sender)) : .pin,
                                   mediaProvider: context.mediaProvider)
            }
            .frame(maxHeight: mapMaxHeight)
            .aspectRatio(mapAspectRatio, contentMode: .fit)
            .clipped()
        } else {
            FormattedBodyText(text: timelineItem.body,
                              trailingReservedSize: timelineItem.trailingReservedSize)
        }
    }
    
    // MARK: - Private
    
    private let mapAspectRatio: Double = 3 / 2
    private let mapMaxHeight: Double = 300
}

/// A compact pin card for a shared location that opens it in Apple Maps, as Freeway draws no maps itself.
struct FreewayLocationCard: View {
    let geoURI: GeoURI
    let messageBody: String
    let openMaps: (URL) -> Void
    
    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(senderDescription ?? FreewayL10n.locationTitle)
                    .font(.compound.bodyLG)
                    .foregroundStyle(.compound.textPrimary)
                    .lineLimit(2)
                Text(L10n.screenShareOpenAppleMaps)
                    .font(.compound.bodySM)
                    .foregroundStyle(.compound.textActionAccent)
            }
        } icon: {
            FileTypeIconView(icon: \.locationPinSolid)
        }
        .labelStyle(.custom(spacing: 8, alignment: .center))
        .padding(.horizontal, 4)
        .contentShape(Rectangle())
        .onTapGesture {
            if let mapsURL {
                openMaps(mapsURL)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.commonSharedLocation)
        .accessibilityHint(L10n.screenShareOpenAppleMaps)
        .accessibilityAddTraits(.isButton)
    }
    
    /// The description the sender wrote, if the body is more than the usual link or geo URI.
    private var senderDescription: String? {
        let text = messageBody.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains("geo:"), !text.contains("://") else { return nil }
        return text
    }
    
    private var mapsURL: URL? {
        let coordinates = String(format: "%.6f,%.6f", geoURI.latitude, geoURI.longitude)
        var components = URLComponents(string: "https://maps.apple.com/")
        components?.queryItems = [URLQueryItem(name: "ll", value: coordinates),
                                  URLQueryItem(name: "q", value: senderDescription ?? coordinates)]
        return components?.url
    }
}

struct LocationRoomTimelineView_Previews: PreviewProvider, TestablePreview {
    static let viewModel = TimelineViewModel.mock
    
    static var previews: some View {
        PreviewScrollView {
            VStack(spacing: 8) {
                states
            }
        }
        .environmentObject(viewModel.context)
        .environment(\.timelineContext, viewModel.context)
        .previewLayout(.sizeThatFits)
        .previewDisplayName("Bubbles")
    }
    
    @ViewBuilder
    static var states: some View {
        LocationRoomTimelineView(timelineItem: .init(id: .randomEvent,
                                                     timestamp: .mock,
                                                     isOutgoing: false,
                                                     isEditable: false,
                                                     canBeRepliedTo: true,
                                                     sender: .init(id: "Bob"),
                                                     content: .init(body: "Fallback geo uri description")))
        
        LocationRoomTimelineView(timelineItem: .init(id: .randomEvent,
                                                     timestamp: .mock,
                                                     isOutgoing: false,
                                                     isEditable: false,
                                                     canBeRepliedTo: true,
                                                     sender: .init(id: "@bob:matrix.org", displayName: "Bob", avatarURL: .mockMXCUserAvatar),
                                                     content: .init(body: "Fallback geo uri description",
                                                                    geoURI: .init(latitude: 41.902782, longitude: 12.496366))))
        LocationRoomTimelineView(timelineItem: .init(id: .randomEvent,
                                                     timestamp: .mock,
                                                     isOutgoing: false,
                                                     isEditable: false,
                                                     canBeRepliedTo: true,
                                                     sender: .init(id: "Bob"),
                                                     content: .init(body: "Fallback geo uri description",
                                                                    geoURI: .init(latitude: 41.902782, longitude: 12.496366),
                                                                    kind: .pin),
                                                     properties: .init(replyDetails: .loaded(sender: .init(id: "@alice:matrix.org", displayName: "Alice"),
                                                                                             eventID: "123",
                                                                                             eventContent: .message(.location(.init(body: "")))))))
    }
}
