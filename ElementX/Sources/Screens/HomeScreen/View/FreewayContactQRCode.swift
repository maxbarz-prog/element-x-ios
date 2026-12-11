//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE files in the repository root for full details.
//

import AVFoundation
import Compound
import SwiftUI

/// The short link that identifies a Freeway user, shared as text or encoded in their QR code.
nonisolated enum FreewayContactLink {
    private static let host = "freewaychat.com"
    private static let pathPrefix = "/u/"
    
    /// A web link such as `https://freewaychat.com/u/max.4821`, so a phone without Freeway can still open something useful.
    static func url(forUsername username: String) -> URL? {
        URL(string: "https://\(host)\(pathPrefix)\(username)")
    }
    
    /// The user ID in a scanned code, or `nil` when it isn't a Freeway contact code.
    static func userID(from scannedData: Data) -> String? {
        String(data: scannedData, encoding: .utf8).flatMap(userID(from:))
    }
    
    /// The user ID in a pasted or opened link, or `nil` when it isn't a Freeway contact link.
    static func userID(from string: String) -> String? {
        guard let components = URLComponents(string: string.trimmingCharacters(in: .whitespacesAndNewlines)),
              components.host == host,
              components.path.hasPrefix(pathPrefix) else {
            return nil
        }
        
        let name = components.path.dropFirst(pathPrefix.count)
        let allowedCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789._=-")
        guard !name.isEmpty, name.unicodeScalars.allSatisfy(allowedCharacters.contains) else { return nil }
        return "@\(name):\(host)"
    }
}

/// Shows the user's own QR code for someone else to scan.
struct FreewayMyQRCodeView: View {
    @Environment(\.dismiss) private var dismiss
    
    let userProfile: UserProfile
    
    @State private var hasCopiedLink = false
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                if let qrCode {
                    Image(uiImage: qrCode)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 280)
                        .padding(16)
                        .background(.white, in: RoundedRectangle(cornerRadius: 16))
                }
                
                Text(userProfile.displayName ?? userProfile.id.userIDLocalpart)
                    .font(.compound.headingMDBold)
                    .foregroundStyle(.compound.textPrimary)
                
                Text(FreewayL10n.contactQRCodeShowMessage)
                    .font(.compound.bodyMD)
                    .foregroundStyle(.compound.textSecondary)
                    .multilineTextAlignment(.center)
                
                if let link {
                    VStack(spacing: 12) {
                        Text(link.absoluteString)
                            .font(.compound.bodySM)
                            .foregroundStyle(.compound.textSecondary)
                            .textSelection(.enabled)
                        
                        HStack(spacing: 12) {
                            Button {
                                UIPasteboard.general.string = link.absoluteString
                                hasCopiedLink = true
                            } label: {
                                Label(hasCopiedLink ? FreewayL10n.contactLinkCopied : FreewayL10n.contactLinkCopy,
                                      systemImage: hasCopiedLink ? "checkmark" : "doc.on.doc")
                            }
                            .buttonStyle(.compound(.secondary, size: .medium))
                            
                            ShareLink(item: link) {
                                Label(L10n.actionShare, systemImage: "square.and.arrow.up")
                            }
                            .buttonStyle(.compound(.secondary, size: .medium))
                        }
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.compound.bgCanvasDefault.ignoresSafeArea())
            .navigationTitle(FreewayL10n.contactQRCodeShowTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.actionDone) { dismiss() }
                }
            }
            .task { await FreewayUsernames.shared.refresh() }
        }
    }
    
    // Links carry the changeable username, never the hidden user ID; nothing is shown until it has loaded.
    private var link: URL? {
        FreewayUsernames.shared.myUsername.flatMap(FreewayContactLink.url(forUsername:))
    }
    
    private var qrCode: UIImage? {
        guard let data = link?.absoluteString.data(using: .utf8) else { return nil }
        return UIImage(qrCodeData: data)
    }
}

/// Scans another user's Freeway QR code.
struct FreewayScanQRCodeView: View {
    @Environment(\.dismiss) private var dismiss
    
    /// Called once with the scanned user's ID.
    let onScan: (String) -> Void
    
    @State private var scannedData: Data?
    @State private var isCameraAllowed: Bool?
    @State private var showsInvalidCodeMessage = false
    
    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                Color.black.ignoresSafeArea()
                
                if isCameraAllowed == true {
                    QRCodeScannerView(result: $scannedData, isScanning: true)
                        .ignoresSafeArea()
                }
                
                VStack(spacing: 16) {
                    Text(message)
                        .font(.compound.bodyMD)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(16)
                        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
                    
                    Button(FreewayL10n.contactLinkPaste) { pasteLink() }
                        .buttonStyle(.compound(.primary))
                }
                .padding(24)
            }
            .navigationTitle(FreewayL10n.contactQRCodeScanTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.actionCancel) { dismiss() }
                }
            }
            .task {
                isCameraAllowed = await AVCaptureDevice.requestAccess(for: .video)
            }
            .onChange(of: scannedData) { _, newValue in
                guard let newValue else { return }
                handleScan(newValue)
            }
        }
    }
    
    private var message: String {
        if isCameraAllowed == false {
            FreewayL10n.contactQRCodeCameraDenied
        } else if showsInvalidCodeMessage {
            FreewayL10n.contactQRCodeInvalid
        } else {
            FreewayL10n.contactQRCodeScanMessage
        }
    }
    
    private func pasteLink() {
        guard let userID = UIPasteboard.general.string.flatMap(FreewayContactLink.userID(from:)) else {
            showsInvalidCodeMessage = true
            return
        }
        open(userID)
    }
    
    private func handleScan(_ data: Data) {
        guard let userID = FreewayContactLink.userID(from: data) else {
            showsInvalidCodeMessage = true
            scannedData = nil
            return
        }
        open(userID)
    }
    
    private func open(_ userID: String) {
        dismiss()
        // Wait for this sheet to finish dismissing before the profile is presented.
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            onScan(userID)
        }
    }
}
