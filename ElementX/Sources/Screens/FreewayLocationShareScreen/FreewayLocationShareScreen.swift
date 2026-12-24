//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Compound
import CoreLocation
import MatrixRustSDK
import SwiftUI

// Freeway has no map service, so a location is shared as a pin that the receiver opens in their own maps app.

enum FreewayLocationShareScreenCoordinatorAction {
    case close
}

/// Presents the sheet that finds the user's current location once and, if they confirm, sends it as a pin.
final class FreewayLocationShareScreenCoordinator: CoordinatorProtocol {
    private let viewModel: FreewayLocationShareScreenViewModel
    private let actionsSubject: PassthroughSubject<FreewayLocationShareScreenCoordinatorAction, Never> = .init()

    var actions: AnyPublisher<FreewayLocationShareScreenCoordinatorAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }

    init(timelineController: TimelineControllerProtocol, appMediator: AppMediatorProtocol) {
        viewModel = FreewayLocationShareScreenViewModel(timelineController: timelineController)
        viewModel.closeAction = { [weak self] in
            self?.actionsSubject.send(.close)
        }
        viewModel.openSettingsAction = {
            appMediator.openAppSettings()
        }
    }

    func toPresentable() -> AnyView {
        AnyView(FreewayLocationShareScreen(viewModel: viewModel))
    }
}

/// Finds the current location with a one-off, while-in-use request and sends it as a static `m.location` event.
final class FreewayLocationShareScreenViewModel: NSObject, ObservableObject, CLLocationManagerDelegate {
    enum Status {
        case locating
        case located(CLLocation)
        case denied
        case failed
    }

    @Published private(set) var status: Status = .locating
    @Published private(set) var isSending = false
    @Published private(set) var hasSendFailed = false

    var closeAction: (() -> Void)?
    var openSettingsAction: (() -> Void)?

    private let timelineController: TimelineControllerProtocol
    private let locationManager: CLLocationManager
    private var hasRequestedLocation = false

    init(timelineController: TimelineControllerProtocol) {
        self.timelineController = timelineController
        // Created on the main actor so that the delegate callbacks arrive there too.
        locationManager = CLLocationManager()

        super.init()

        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.delegate = self
        // Core Location also reports the status once the delegate is set; the flags make a repeat harmless.
        locationManagerDidChangeAuthorization(locationManager)
    }

    func share() {
        guard case .located(let location) = status, !isSending else { return }

        let latitude = location.coordinate.latitude
        let longitude = location.coordinate.longitude
        let uncertainty: Double? = location.horizontalAccuracy >= 0 ? location.horizontalAccuracy.rounded() : nil
        let geoURI = GeoURI(latitude: latitude, longitude: longitude, uncertainty: uncertainty)
        // A plain link, so the message is readable in any Matrix client.
        let body = "📍 https://maps.google.com/?q=\(String(format: "%.6f", latitude)),\(String(format: "%.6f", longitude))"

        isSending = true
        hasSendFailed = false

        Task {
            let result = await timelineController.sendLocation(body: body,
                                                               geoURI: geoURI,
                                                               description: nil,
                                                               zoomLevel: 15,
                                                               assetType: .sender)
            isSending = false

            switch result {
            case .success:
                closeAction?()
            case .failure:
                MXLog.error("Failed sending the location.")
                hasSendFailed = true
            }
        }
    }

    func retry() {
        status = .locating
        hasRequestedLocation = true
        locationManager.requestLocation()
    }

    func cancel() {
        closeAction?()
    }

    func openSettings() {
        openSettingsAction?()
    }

    // MARK: - CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            guard !hasRequestedLocation else { return }
            hasRequestedLocation = true
            status = .locating
            manager.requestLocation()
        case .denied, .restricted:
            status = .denied
        @unknown default:
            status = .denied
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        status = .located(location)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        MXLog.error("Failed finding the location: \(error)")

        if (error as? CLError)?.code == .denied {
            status = .denied
        } else if case .located = status {
            // Keep the location already found.
        } else {
            status = .failed
        }
    }
}

struct FreewayLocationShareScreen: View {
    @ObservedObject var viewModel: FreewayLocationShareScreenViewModel

    @State private var sheetHeight: CGFloat = .zero
    private let topPadding: CGFloat = 24

    var body: some View {
        ScrollView {
            VStack(spacing: 32) {
                header
                actions
            }
            .padding(.bottom, 16)
            .readHeight($sheetHeight)
        }
        .scrollBounceBehavior(.basedOnSize)
        .padding(.top, topPadding) // For the drag indicator
        .presentationDetents([.height(sheetHeight + topPadding)])
        .presentationDragIndicator(.visible)
        .presentationBackground(.compound.bgCanvasDefault)
    }

    private var header: some View {
        VStack(spacing: 16) {
            CompoundIcon(\.locationPinSolid, size: .medium, relativeTo: .compound.headingMDBold)
                .foregroundStyle(.compound.iconPrimary)
                .accessibilityHidden(true)

            VStack(spacing: 8) {
                Text(title)
                    .multilineTextAlignment(.center)
                    .font(.compound.headingMDBold)
                    .foregroundStyle(.compound.textPrimary)
                    .accessibilityAddTraits(.isHeader)

                if let message {
                    Text(message)
                        .multilineTextAlignment(.center)
                        .font(.compound.bodyMD)
                        .foregroundStyle(.compound.textSecondary)
                }

                if viewModel.hasSendFailed {
                    Text(L10n.errorUnknown)
                        .multilineTextAlignment(.center)
                        .font(.compound.bodyMD)
                        .foregroundStyle(.compound.textCriticalPrimary)
                }
            }
        }
        .padding(.horizontal, 24)
    }

    private var actions: some View {
        VStack(spacing: 16) {
            switch viewModel.status {
            case .locating:
                ProgressView()
            case .located:
                Button {
                    viewModel.share()
                } label: {
                    Text(L10n.actionShare)
                }
                .buttonStyle(.compound(.primary))
                .disabled(viewModel.isSending)
            case .denied:
                Button {
                    viewModel.openSettings()
                } label: {
                    Text(L10n.actionOpenSettings)
                }
                .buttonStyle(.compound(.primary))
            case .failed:
                Button {
                    viewModel.retry()
                } label: {
                    Text(L10n.actionTryAgain)
                }
                .buttonStyle(.compound(.primary))
            }

            Button {
                viewModel.cancel()
            } label: {
                Text(L10n.actionCancel)
            }
            .buttonStyle(.compound(.tertiary))
        }
        .padding(.horizontal, 16)
    }

    private var title: String {
        switch viewModel.status {
        case .locating:
            return FreewayL10n.locationFinding
        case .located, .denied, .failed:
            return FreewayL10n.locationShareTitle
        }
    }

    private var message: String? {
        switch viewModel.status {
        case .locating:
            return nil
        case .located(let location):
            guard location.horizontalAccuracy >= 0 else { return nil }
            return FreewayL10n.locationAccuracy(Self.distanceText(location.horizontalAccuracy))
        case .denied:
            return L10n.dialogPermissionLocationDescriptionIos(InfoPlistReader.main.bundleDisplayName)
        case .failed:
            return L10n.errorFailedLocatingUser(InfoPlistReader.main.bundleDisplayName)
        }
    }

    private static func distanceText(_ meters: CLLocationAccuracy) -> String {
        let formatter = MeasurementFormatter()
        formatter.unitOptions = .naturalScale
        formatter.unitStyle = .medium
        formatter.numberFormatter.maximumFractionDigits = 0
        return formatter.string(from: Measurement(value: meters, unit: UnitLength.meters))
    }
}
