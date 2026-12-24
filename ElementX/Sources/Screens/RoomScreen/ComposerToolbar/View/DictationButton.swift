//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

/// The composer's microphone button: a microphone to start dictating, then a stop button with a gently pulsing halo while listening.
struct DictationButton: View {
    @Environment(\.isEnabled) private var isEnabled

    let isListening: Bool
    let action: () -> Void

    @State private var isPulsing = false

    private let impactFeedbackGenerator = UIImpactFeedbackGenerator()

    private var microphoneColour: Color {
        guard isEnabled else { return .compound.iconDisabled }
        return Compound.supportsGlass ? .compound.iconPrimary : .compound.iconSecondary
    }

    var body: some View {
        Button {
            impactFeedbackGenerator.impactOccurred()
            action()
        } label: {
            if isListening {
                CompoundIcon(\.stopSolid,
                             size: Compound.supportsGlass ? .medium : .small,
                             relativeTo: .compound.headingLG)
                    .foregroundColor(.compound.iconOnSolidPrimary)
                    .scaledPadding(Compound.supportsGlass ? 10 : 8, relativeTo: .compound.headingLG)
                    .background(.compound.bgActionPrimaryRest, in: .circle)
                    .background {
                        Circle()
                            .fill(Color.compound.bgActionPrimaryRest)
                            .scaleEffect(isPulsing ? 1.3 : 1)
                            .opacity(isPulsing ? 0 : 0.4)
                    }
                    .compositingGroup()
                    .onAppear {
                        withAnimation(.easeOut(duration: 1).repeatForever(autoreverses: false).disabledDuringTests()) {
                            isPulsing = true
                        }
                    }
                    .onDisappear {
                        isPulsing = false
                    }
            } else {
                CompoundIcon(Compound.supportsGlass ? \.micOnSolid : \.micOn,
                             size: .medium,
                             relativeTo: .compound.headingLG)
                    .foregroundColor(microphoneColour)
                    .scaledPadding(Compound.supportsGlass ? 10 : 6, relativeTo: .compound.headingLG)
            }
        }
        .buttonStyle(DictationButtonStyle())
        .accessibilityLabel(isListening ? FreewayL10n.a11yStopDictation : FreewayL10n.a11yDictateMessage)
    }
}

private struct DictationButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        if #available(iOS 26, *) {
            if isEnabled {
                configuration.label
                    .snapshotableGlassEffect(.regular.interactive(),
                                             snapshotBackground: .compound.bgSubtleSecondary,
                                             in: .circle)
            } else {
                configuration.label
                    .background(.compound.bgSubtlePrimary, in: .circle)
            }
        } else {
            configuration.label
                .opacity(configuration.isPressed ? 0.6 : 1)
        }
    }
}

struct DictationButton_Previews: PreviewProvider, TestablePreview {
    static var previews: some View {
        HStack(spacing: 12) {
            DictationButton(isListening: false) { }
                .disabled(true)
            DictationButton(isListening: false) { }
            DictationButton(isListening: true) { }
        }
    }
}
