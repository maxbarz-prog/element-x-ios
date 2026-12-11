//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

/// The ⋯ menu in the chat header: mute, block (one-to-one chats), report and leave.
struct FreewayChatMenu: View {
    @ObservedObject var context: RoomScreenViewModelType.Context
    
    @State private var isConfirmingBlock = false
    @State private var isConfirmingLeave = false
    
    var body: some View {
        Menu {
            Button { context.send(viewAction: .toggleMute) } label: {
                if context.viewState.isMuted {
                    Label(L10n.commonUnmute, icon: \.notifications)
                } else {
                    Label(L10n.commonMute, icon: \.notificationsOff)
                }
            }
            
            if context.viewState.dmRecipientUserID != nil {
                Button(role: .destructive) { isConfirmingBlock = true } label: {
                    Label(L10n.screenDmDetailsBlockUser, icon: \.block)
                }
            }
            
            Button(role: .destructive) { context.send(viewAction: .reportRoom) } label: {
                Label(L10n.actionReportRoom, icon: \.chatProblem)
            }
            
            Button(role: .destructive) { isConfirmingLeave = true } label: {
                Label(L10n.actionLeaveRoom, icon: \.leave)
            }
        } label: {
            CompoundIcon(\.overflowHorizontal)
        }
        .confirmationDialog(L10n.screenDmDetailsBlockUser, isPresented: $isConfirmingBlock, titleVisibility: .visible) {
            Button(L10n.screenDmDetailsBlockAlertAction, role: .destructive) {
                context.send(viewAction: .blockDMRecipient)
            }
            Button(L10n.actionCancel, role: .cancel) { }
        } message: {
            Text(L10n.screenDmDetailsBlockAlertDescription)
        }
        .confirmationDialog(L10n.screenRoomDetailsLeaveRoomTitle, isPresented: $isConfirmingLeave, titleVisibility: .visible) {
            Button(L10n.actionLeaveRoom, role: .destructive) {
                context.send(viewAction: .leaveRoom)
            }
            Button(L10n.actionCancel, role: .cancel) { }
        } message: {
            Text(L10n.leaveRoomAlertSubtitle)
        }
    }
}
