//
// SPDX-License-Identifier: AGPL-3.0-only
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

/// Lets the user change their Freeway username, checking it as they type.
struct FreewayUsernameScreen: View {
    @Environment(\.dismiss) private var dismiss

    @State private var username: String
    @State private var problem: FreewayUsernames.Problem?
    @State private var isChecking = false
    @State private var isSaving = false

    private let current: String

    init(current: String) {
        self.current = current
        _username = State(initialValue: current)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(FreewayL10n.usernameTitle, text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.asciiCapable)
                        .submitLabel(.done)
                        .onSubmit(save)
                } footer: {
                    Text(footer)
                        .compoundListSectionFooter()
                        .foregroundStyle(problem == nil ? Color.compound.textSecondary : Color.compound.textCriticalPrimary)
                }
            }
            .compoundList()
            .navigationTitle(FreewayL10n.usernameChangeTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.actionCancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.actionSave, action: save)
                        .disabled(!canSave)
                }
            }
            .task(id: normalized) { await check() }
        }
    }

    private var normalized: String {
        username.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var canSave: Bool {
        normalized != current && !normalized.isEmpty && problem == nil && !isChecking && !isSaving
    }

    private var footer: String {
        switch problem {
        case .invalid: FreewayL10n.usernameInvalid
        case .reserved, .taken: FreewayL10n.usernameTaken
        case .unavailable: L10n.errorUnknown
        case nil: FreewayL10n.usernameFooter
        }
    }

    private func check() async {
        guard normalized != current, !normalized.isEmpty else {
            problem = nil
            return
        }
        isChecking = true
        defer { isChecking = false }
        // Waits for a pause in typing before asking the server.
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        problem = await FreewayUsernames.shared.problem(with: normalized)
    }

    private func save() {
        guard canSave else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            switch await FreewayUsernames.shared.change(to: normalized) {
            case .success:
                dismiss()
            case .failure(let failure):
                problem = failure
            }
        }
    }
}
