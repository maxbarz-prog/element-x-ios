//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE files in the repository root for full details.
//

import AVFoundation
import Compound
import SwiftUI

/// The link encoded in a Freeway contact QR code.
nonisolated enum FreewayContactLink {
    private static let host = "freewaychat.com"
    private static let path = "/add"
    private static let userQueryItem = "u"
    
    /// A web link identifying a user, so a phone without Freeway can still open something useful.
    static func url(for userID: String) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = path
        components.queryItems = [URLQueryItem(name: userQueryItem, value: userID)]
        return components.url
    }
    
    /// The user ID in a scanned code, or `nil` when it isn't a Freeway contact code.
    static func userID(from scannedData: Data) -> String? {
        guard let string = String(data: scannedData, encoding: .utf8),
              let components = URLComponents(string: string),
              components.host == host,
              components.path == path,
              let userID = components.queryItems?.first(where: { $0.name == userQueryItem })?.value,
              userID.hasPrefix("@"),
              userID.contains(":") else {
            return nil
        }
        return userID
    }
}

/// Shows the user's own QR code for someone else to scan.
struct FreewayMyQRCodeView: View {
    @Environment(\.dismiss) private var dismiss
    
    let userProfile: UserProfile
    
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
        }
    }
    
    private var qrCode: UIImage? {
        guard let data = FreewayContactLink.url(for: userProfile.id)?.absoluteString.data(using: .utf8) else { return nil }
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
                
                Text(message)
                    .font(.compound.bodyMD)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(16)
                    .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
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
    
    private func handleScan(_ data: Data) {
        guard let userID = FreewayContactLink.userID(from: data) else {
            showsInvalidCodeMessage = true
            scannedData = nil
            return
        }
        dismiss()
        // Wait for this sheet to finish dismissing before the profile is presented.
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            onScan(userID)
        }
    }
}
