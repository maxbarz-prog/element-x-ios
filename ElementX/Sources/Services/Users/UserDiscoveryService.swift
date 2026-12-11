//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

final class UserDiscoveryService: UserDiscoveryServiceProtocol {
    private let clientProxy: ClientProxyProtocol
    
    init(clientProxy: ClientProxyProtocol) {
        self.clientProxy = clientProxy
    }
    
    func searchProfiles(with searchQuery: String) async -> Result<[UserProfile], UserDiscoveryErrorType> {
        async let queriedProfile = profileIfPossible(with: searchQuery)
        async let usernameProfiles = profilesForUsernamePrefix(searchQuery)
        
        do {
            let searchedUsers = try await clientProxy.searchUsers(searchTerm: searchQuery, limit: 10).get()
            var users = await merge(queriedProfile: queriedProfile, searchResults: searchedUsers)
            // People found by their Freeway username come after exact matches, without duplicates.
            for profile in await usernameProfiles where !users.contains(where: { $0.id == profile.id }) {
                users.append(profile)
            }
            return .success(filterAccountOwner(users))
        } catch {
            // we want to show the profile (if any) even if the search fails
            if let queriedProfile = await queriedProfile {
                return .success([queriedProfile])
            } else {
                return .failure(.failedSearchingUsers)
            }
        }
    }
    
    private func merge(queriedProfile: UserProfile?, searchResults: SearchUsersResults) -> [UserProfile] {
        let searchResults = searchResults.results
        
        guard let queriedProfile else {
            return searchResults
        }
        
        let filteredSearchResult = searchResults.filter {
            $0.id != queriedProfile.id
        }
        
        return [queriedProfile] + filteredSearchResult
    }
    
    private func profileIfPossible(with searchQuery: String) async -> UserProfile? {
        guard searchQuery.isMatrixIdentifier else {
            return await profileForNameOrLink(searchQuery)
        }
        
        guard searchQuery != clientProxy.userID else {
            return nil
        }
        
        let getProfileResult = try? await clientProxy.profile(for: searchQuery).get()
        
        // fallback to a "local profile" if the profile api fails
        return getProfileResult ?? .init(userID: searchQuery)
    }
    
    /// Up to 5 people whose Freeway username starts with the search text.
    private func profilesForUsernamePrefix(_ searchQuery: String) async -> [UserProfile] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard query.count >= 2, !query.contains(":") else { return [] }
        
        var profiles = [UserProfile]()
        for match in await FreewayUsernames.shared.search(query).prefix(5) where match.userID != clientProxy.userID {
            if let profile = try? await clientProxy.profile(for: match.userID).get() {
                profiles.append(profile)
            }
        }
        return profiles
    }
    
    /// Finds someone from their username (`max.4821`) or a pasted contact link, so nobody has to type a full user ID.
    private func profileForNameOrLink(_ searchQuery: String) async -> UserProfile? {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        
        // A username, typed or inside a link, is looked up first.
        let linkedName = FreewayContactLink.userID(from: query)?.userIDLocalpart
        if let userID = await FreewayUsernames.shared.userID(forUsername: linkedName ?? query), userID != clientProxy.userID {
            return try? await clientProxy.profile(for: userID).get()
        }
        
        let userID: String
        if let linkedUserID = FreewayContactLink.userID(from: query) {
            userID = linkedUserID
        } else if let serverName = clientProxy.userIDServerName,
                  let namedUserID = FreewayContactLink.userID(from: "https://\(serverName)/u/\(query)") {
            userID = namedUserID
        } else {
            return nil
        }
        
        guard userID != clientProxy.userID else { return nil }
        
        // Unlike a typed user ID there is no fallback here: a name only counts if that account really exists.
        return try? await clientProxy.profile(for: userID).get()
    }
    
    private func filterAccountOwner(_ profiles: [UserProfile]) -> [UserProfile] {
        let accountOwnerID = clientProxy.userID
        return profiles.filter { $0.id != accountOwnerID }
    }
}

private extension String {
    var isMatrixIdentifier: Bool {
        MatrixEntityRegex.isMatrixUserIdentifier(self)
    }
}
