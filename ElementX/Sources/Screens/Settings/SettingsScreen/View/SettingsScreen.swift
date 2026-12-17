//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SFSafeSymbols
import SwiftUI

struct SettingsScreen: View {
    @Bindable var context: SettingsScreenViewModel.Context
    
    @State private var isConfirmingSignOut = false
    @State private var isConfirmingDeleteAccount = false
    @State private var isEditingUsername = false
    @AppStorage(FreewayTranslationSettings.languageKey) private var translationLanguage = FreewayTranslationSettings.automaticLanguage
    
    var body: some View {
        Form {
            userSection
            
            if context.viewState.showSwitchAccountsSection {
                switchAccountsSection
            }
            
            usernameSection
            
            translationSection
            
            accountSettingsSection
            
            signOutSection
            
            appSettingsSection
        }
        .compoundList()
        .onChange(of: translationLanguage) {
            FreewayTranslator.shared.registerReadingLanguage()
        }
        .navigationTitle(L10n.commonSettings)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(context.viewState.navigationBarVisibility, for: .navigationBar)
        .toolbar { toolbar }
        .sheet(isPresented: $context.isPresentingStatusPicker) {
            SettingsScreenUserStatusPickerView { action in
                context.send(viewAction: .userStatus(action))
            }
            .presentationDetents([.medium])
            .presentationBackground(.compound.bgCanvasDefault)
        }
    }
    
    private var userSection: some View {
        Section {
            AccountPicker.CurrentAccountRow(profile: context.viewState.userProfile,
                                            mediaProvider: context.mediaProvider,
                                            subtitle: FreewayUsernames.shared.myUsername.map { "@" + $0 }) {
                context.send(viewAction: .userDetails)
            }
            
            if context.viewState.showUserStatusInput {
                SettingsScreenUserStatusRow(mode: context.viewState.userStatusRowMode) { action in
                    context.send(viewAction: .userStatus(action))
                }
            }
        }
    }
    
    private var switchAccountsSection: some View {
        Section {
            if context.viewState.otherAccounts.isEmpty {
                addAccountRow
            } else {
                AccountPicker.HeaderRow(otherAccounts: context.viewState.otherAccounts,
                                        isExpanded: context.hasExpandedAccountPicker) {
                    withAnimation {
                        context.hasExpandedAccountPicker.toggle()
                    }
                }
                
                if context.hasExpandedAccountPicker {
                    ForEach(context.viewState.otherAccounts, id: \.userID) { account in
                        AccountPicker.AccountRow(account: account) {
                            context.send(viewAction: .switchAccount(userID: account.userID))
                        }
                        .accessibilityIdentifier(A11yIdentifiers.settingsScreen.otherAccount(account.userID))
                    }
                    
                    if context.viewState.showAddAccountRow {
                        addAccountRow
                    }
                }
            }
        }
    }
    
    private var addAccountRow: some View {
        ListRow(label: .default(title: L10n.commonAddAnotherAccount,
                                icon: \.plus),
                kind: .navigationLink {
                    context.send(viewAction: .addAccount)
                })
                .accessibilityIdentifier(A11yIdentifiers.settingsScreen.addAccount)
    }
    
    private var accountSettingsSection: some View {
        Section {
            if let url = context.viewState.accountProfileURL {
                ListRow(label: .default(title: L10n.actionManageAccountAndDevices,
                                        icon: \.userProfile),
                        kind: .button {
                            context.send(viewAction: .manageAccount(url: url))
                        })
                        .accessibilityIdentifier(A11yIdentifiers.settingsScreen.account)
            }
            
            ListRow(label: .default(title: L10n.screenNotificationSettingsTitle,
                                    icon: \.notifications),
                    kind: .navigationLink {
                        context.send(viewAction: .notifications)
                    })
                    .accessibilityIdentifier(A11yIdentifiers.settingsScreen.notifications)
            
            ListRow(label: .default(title: L10n.commonModerationAndSafety,
                                    icon: \.admin),
                    kind: .navigationLink {
                        context.send(viewAction: .moderationAndSafety)
                    })
            
            if context.viewState.isBugReportServiceEnabled {
                ListRow(label: .default(title: L10n.commonReportAProblem,
                                        icon: \.chatProblem),
                        kind: .navigationLink {
                            context.send(viewAction: .reportBug)
                        })
                        .accessibilityIdentifier(A11yIdentifiers.settingsScreen.reportBug)
            }
        } header: {
            Text(L10n.commonAccountSettings)
                .compoundListSectionHeader()
        }
    }
    
    private var signOutSection: some View {
        Section {
            // Freeway has no encrypted chats to lose, so signing out is a plain question, not Element's recovery-key screens.
            ListRow(label: .action(title: FreewayL10n.signOut,
                                   icon: \.close,
                                   role: .destructive),
                    kind: .button {
                        isConfirmingSignOut = true
                    })
                    .accessibilityIdentifier(A11yIdentifiers.settingsScreen.logout)
                    .confirmationDialog(FreewayL10n.signOutConfirmTitle, isPresented: $isConfirmingSignOut, titleVisibility: .visible) {
                        Button(FreewayL10n.signOut, role: .destructive) {
                            context.send(viewAction: .logout)
                        }
                        Button(L10n.actionCancel, role: .cancel) { }
                    }
            
            if context.viewState.showAccountDeactivation {
                // A plain question like Sign out, instead of Element's separate deletion page.
                ListRow(label: .action(title: L10n.actionDeleteAccount,
                                       icon: \.delete,
                                       role: .destructive),
                        kind: .button {
                            isConfirmingDeleteAccount = true
                        })
                        .confirmationDialog(FreewayL10n.deleteAccountConfirmTitle, isPresented: $isConfirmingDeleteAccount, titleVisibility: .visible) {
                            Button(L10n.actionDeleteAccount, role: .destructive) {
                                context.send(viewAction: .confirmDeleteAccount)
                            }
                            Button(L10n.actionCancel, role: .cancel) { }
                        } message: {
                            Text(FreewayL10n.deleteAccountConfirmMessage)
                        }
            }
        }
    }
    
    /// The changeable username people find you by and that your contact link carries.
    private var usernameSection: some View {
        Section {
            ListRow(label: .default(title: FreewayL10n.usernameTitle, icon: \.userProfile),
                    details: .title(FreewayUsernames.shared.myUsername ?? ""),
                    kind: .button {
                        if FreewayUsernames.shared.myUsername != nil {
                            isEditingUsername = true
                        }
                    })
        }
        .task { await FreewayUsernames.shared.refresh() }
        .sheet(isPresented: $isEditingUsername) {
            FreewayUsernameScreen(current: FreewayUsernames.shared.myUsername ?? "")
        }
    }
    
    private var translationSection: some View {
        Section {
            ListRow(label: .default(title: FreewayL10n.translationLanguage,
                                    icon: \.public),
                    kind: .picker(selection: $translationLanguage,
                                  items: translationLanguageItems))
        } header: {
            Text(FreewayL10n.translationTitle)
                .compoundListSectionHeader()
        }
    }
    
    private var translationLanguageItems: [(title: String, tag: String)] {
        [(title: FreewayL10n.translationLanguageAutomatic, tag: FreewayTranslationSettings.automaticLanguage)]
            + FreewayTranslationSettings.languages.map { (title: FreewayTranslationSettings.flaggedName(for: $0), tag: $0) }
    }
    
    private var appSettingsSection: some View {
        Section {
            ListRow(label: .default(title: L10n.commonAppearance,
                                    icon: \.darkMode),
                    kind: .picker(selection: $context.appAppearance,
                                  items: AppAppearance.allCases.map { (title: $0.name, tag: $0) }))
            
            ListRow(label: .default(title: L10n.commonMediaUploadQuality,
                                    icon: \.image),
                    kind: .navigationLink {
                        context.send(viewAction: .mediaUploadQuality)
                    })
            
            ListRow(label: .default(title: L10n.commonScreenLock,
                                    icon: \.lock),
                    kind: .navigationLink {
                        context.send(viewAction: .appLock)
                    })
                    .accessibilityIdentifier(A11yIdentifiers.settingsScreen.screenLock)
            
            ListRow(label: .default(title: L10n.commonLocationSharing,
                                    icon: \.locationPin),
                    kind: .navigationLink {
                        context.send(viewAction: .locationSharing)
                    })
            
            if context.viewState.showAnalyticsSettings {
                ListRow(label: .default(title: L10n.commonAnalytics,
                                        icon: \.chart),
                        kind: .navigationLink {
                            context.send(viewAction: .analytics)
                        })
                        .accessibilityIdentifier(A11yIdentifiers.settingsScreen.analytics)
            }
            
            ListRow(label: .default(title: L10n.commonAbout,
                                    icon: \.info),
                    kind: .navigationLink {
                        context.send(viewAction: .about)
                    })
                    .accessibilityIdentifier(A11yIdentifiers.settingsScreen.about)
        } header: {
            Text(L10n.commonAppSettings)
                .compoundListSectionHeader()
        } footer: {
            versionSection
        }
    }
    
    private var versionSection: some View {
        VStack(spacing: 0) {
            versionText
                .frame(maxWidth: .infinity)
            
            if let deviceID = context.viewState.deviceID {
                Text(deviceID)
            }
        }
        .compoundListSectionFooter()
        .textSelection(.enabled)
        .padding(.top, 24)
        .onTapGesture(count: 7) {
            context.send(viewAction: .enableDeveloperOptions)
        }
    }
    
    private var versionText: Text {
        // Let's not snapshot a changing version string.
        let shortVersion = ProcessInfo.isRunningTests ? "0.0.0" : InfoPlistReader.main.bundleShortVersionString
        let version = ProcessInfo.isRunningTests ? "1" : InfoPlistReader.main.bundleVersion
        return Text(L10n.settingsVersionNumber(shortVersion, version))
    }
    
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            ToolbarButton(role: .close) { context.send(viewAction: .close) }
                .accessibilityIdentifier(A11yIdentifiers.settingsScreen.done)
        }
    }
    
    @ViewBuilder
    private var securitySectionBadge: some View {
        if context.viewState.showSecuritySectionBadge {
            BadgeView(size: 10)
        }
    }
}

private extension AppAppearance {
    var name: String {
        switch self {
        case .system:
            L10n.themeSystem
        case .light:
            L10n.themeLight
        case .dark:
            L10n.themeDark
        }
    }
}

// MARK: - Previews

@available(iOS 26.0, *)
struct SettingsScreen_Previews: PreviewProvider, TestablePreview {
    static let viewModel = makeViewModel()
    static let bugReportDisabledViewModel = makeViewModel(isBugReportServiceEnabled: false)
    static let twoAccountsViewModel = makeViewModel(otherAccounts: [bob(unreadCount: 3)])
    static let twoAccountsCollapsedViewModel = makeViewModel(otherAccounts: [bob(unreadCount: 3)],
                                                             hasExpandedAccountPicker: false)
    static let threeAccountsViewModel = makeViewModel(otherAccounts: [bob(unreadCount: 5, status: .mockHoliday),
                                                                      account(userID: "@charlie:element.io")])
    static let fiveAccountsCollapsedViewModel = makeViewModel(otherAccounts: [bob(unreadCount: 5, status: .mockHoliday),
                                                                              account(userID: "@charlie:element.io"),
                                                                              account(userID: "@dan:matrix.org", displayName: "Dan"),
                                                                              account(userID: "@eve:example.com", displayName: "Eve")],
                                                              hasExpandedAccountPicker: false)
    
    static var previews: some View {
        ElementNavigationStack {
            SettingsScreen(context: viewModel.context)
        }
        .snapshotPreferences(expect: viewModel.context.observe(\.viewState.accountProfileURL).map { $0 != nil })
        .frame(height: 1300)
        .previewLayout(.sizeThatFits)
        .previewDisplayName("Default")
        
        ElementNavigationStack {
            SettingsScreen(context: bugReportDisabledViewModel.context)
        }
        .snapshotPreferences(expect: bugReportDisabledViewModel.context.observe(\.viewState.accountProfileURL).map { $0 != nil })
        .frame(height: 1250)
        .previewLayout(.sizeThatFits)
        .previewDisplayName("Bug report disabled")
        
        ElementNavigationStack {
            SettingsScreen(context: twoAccountsViewModel.context)
        }
        .snapshotPreferences(expect: twoAccountsViewModel.context.observe(\.viewState.accountProfileURL).map { $0 != nil })
        .frame(height: 1400)
        .previewLayout(.sizeThatFits)
        .previewDisplayName("Two accounts")
        
        ElementNavigationStack {
            SettingsScreen(context: twoAccountsCollapsedViewModel.context)
        }
        .snapshotPreferences(expect: twoAccountsCollapsedViewModel.context.observe(\.viewState.accountProfileURL).map { $0 != nil })
        .frame(height: 1300)
        .previewLayout(.sizeThatFits)
        .previewDisplayName("Two accounts collapsed")
        
        ElementNavigationStack {
            SettingsScreen(context: threeAccountsViewModel.context)
        }
        .snapshotPreferences(expect: threeAccountsViewModel.context.observe(\.viewState.accountProfileURL).map { $0 != nil })
        .frame(height: 1450)
        .previewLayout(.sizeThatFits)
        .previewDisplayName("Three accounts")
        
        ElementNavigationStack {
            SettingsScreen(context: fiveAccountsCollapsedViewModel.context)
        }
        .snapshotPreferences(expect: fiveAccountsCollapsedViewModel.context.observe(\.viewState.accountProfileURL).map { $0 != nil })
        .frame(height: 1300)
        .previewLayout(.sizeThatFits)
        .previewDisplayName("Five accounts collapsed")
    }
    
    static func makeViewModel(isBugReportServiceEnabled: Bool = true,
                              otherAccounts: [UserSessionDetails] = [],
                              hasExpandedAccountPicker: Bool = true) -> SettingsScreenViewModel {
        let userSettings = UserSettings.mock()
        userSettings.app.multiAccountEnabled = true
        userSettings.app.linkNewDeviceEnabled = true
        userSettings.app.hasExpandedAccountPicker = hasExpandedAccountPicker
        if !isBugReportServiceEnabled {
            userSettings.account.bugReportRageshakeConfiguration.applyRemoteValue(.disabled)
        }
        let userSession = UserSessionMock(.init(clientProxy: ClientProxyMock(.init(userID: "@alice:example.com",
                                                                                   deviceID: "AAAAAAAAAAA",
                                                                                   displayName: "Alice Liddell",
                                                                                   status: .mockFocussing)),
                                                userSettings: userSettings))
        return SettingsScreenViewModel(userSession: userSession,
                                       availableSessionsPublisher: .init([.init(userSession: userSession)] + otherAccounts),
                                       isInSecondaryWindow: false,
                                       userIndicatorController: UserIndicatorControllerMock())
    }
    
    static func bob(unreadCount: Int, status: UserStatus = .init()) -> UserSessionDetails {
        account(userID: "@bob:matrix.org", displayName: "Bob", unreadCount: unreadCount, status: status)
    }
    
    static func account(userID: String, displayName: String? = nil, unreadCount: Int = 0, status: UserStatus = .init()) -> UserSessionDetails {
        UserSessionDetails(userProfile: UserProfile(userID: userID, displayName: displayName, status: status),
                           unreadCount: unreadCount,
                           mediaProvider: MediaProviderMock(.init()))
    }
}
