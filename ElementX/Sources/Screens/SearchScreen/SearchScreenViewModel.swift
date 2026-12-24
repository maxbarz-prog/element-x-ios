//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import AsyncAlgorithms
import Combine
import SwiftUI

typealias SearchScreenViewModelType = StateStoreViewModelV2<SearchScreenViewState, SearchScreenViewAction>

class SearchScreenViewModel: SearchScreenViewModelType, SearchScreenViewModelProtocol {
    /// The number of entries kept in the search history.
    private static let maximumBreadcrumbCount = 25
    /// The shortest query worth asking the user directory about.
    private static let minimumPeopleQueryLength = 2
    
    private let roomSummaryProvider: RoomSummaryProviderProtocol
    private let clientProxy: ClientProxyProtocol
    private let searchService: SearchServiceProxyProtocol
    private let userDiscoveryService: UserDiscoveryServiceProtocol
    private let userIndicatorController: UserIndicatorControllerProtocol
    private let userSettings: UserSettings
    private var searchQueryObservationTask: Task<Void, Never>?
    private var setQueryTask: Task<Void, Never>?
    private var searchPeopleTask: Task<Void, Never>?
    
    private let actionsSubject: PassthroughSubject<SearchScreenViewModelAction, Never> = .init()
    var actionsPublisher: AnyPublisher<SearchScreenViewModelAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    init(roomSummaryProvider: RoomSummaryProviderProtocol,
         userSession: UserSessionProtocol,
         userDiscoveryService: UserDiscoveryServiceProtocol,
         userIndicatorController: UserIndicatorControllerProtocol,
         initialSearchQuery: String = "") {
        self.roomSummaryProvider = roomSummaryProvider
        clientProxy = userSession.clientProxy
        searchService = userSession.clientProxy.searchService
        self.userDiscoveryService = userDiscoveryService
        self.userIndicatorController = userIndicatorController
        userSettings = userSession.userSettings
        
        super.init(initialViewState: SearchScreenViewState(bindings: .init(searchQuery: initialSearchQuery)),
                   mediaProvider: userSession.mediaProvider)
        
        roomSummaryProvider.roomListPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] summaries in
                self?.updateRooms(with: summaries)
            }
            .store(in: &cancellables)
        
        searchService.resultsPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] results in
                guard let self else { return }
                // A previous query's fetch can complete after the field was cleared; drop its late results.
                guard !state.bindings.searchQuery.isEmpty else {
                    state.messages = []
                    return
                }
                state.messages = results.map { result in
                    SearchScreenMessage(result,
                                        roomSummary: clientProxy.roomSummaryForIdentifier(result.roomID),
                                        isOutgoing: result.sender.id == clientProxy.userID)
                }
            }
            .store(in: &cancellables)
        
        // The room list is empty on a cold start, so the room breadcrumbs are re-resolved as it loads.
        userSettings.account.searchBreadcrumbsPublisher
            .combineLatest(clientProxy.staticRoomSummaryProvider.roomListPublisher)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] storedBreadcrumbs, _ in
                guard let self else { return }
                let breadcrumbs = makeBreadcrumbs(from: storedBreadcrumbs)
                guard breadcrumbs != state.breadcrumbs else { return }
                state.breadcrumbs = breadcrumbs
            }
            .store(in: &cancellables)
        
        searchService.paginationStatePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] paginationState in
                self?.state.isLoadingMessages = paginationState == .loading
            }
            .store(in: &cancellables)
        
        // Room search is fast so it reacts to every keystroke; people and message searches debounce inside updateFilter,
        // which flips the loading indicators on straight away so the empty state doesn't flash while they're pending.
        let searchQueryStream = context.observe(\.viewState.bindings.searchQuery).removeDuplicates()
        searchQueryObservationTask = Task { [weak self] in
            for await searchQuery in searchQueryStream {
                self?.updateFilter(for: searchQuery)
            }
        }
        
        updateRooms(with: roomSummaryProvider.roomListPublisher.value)
        state.breadcrumbs = makeBreadcrumbs(from: userSettings.account.searchBreadcrumbs)
    }
    
    isolated deinit {
        searchQueryObservationTask?.cancel()
        setQueryTask?.cancel()
        searchPeopleTask?.cancel()
    }
    
    // MARK: - Public
    
    override func process(viewAction: SearchScreenViewAction) {
        MXLog.info("View model: received view action: \(viewAction)")
        
        switch viewAction {
        case .appeared:
            // Messages are always searched, so opening search signals the user wants history to be searchable.
            clientProxy.startSearchBackfill(strategy: .foreground)
            // The provider is shared, so other consumers may have changed its filter while we were off-screen.
            // Re-apply ours on every appearance to keep the displayed results in sync with the query.
            updateFilter(for: state.bindings.searchQuery)
        case .submitQuery:
            guard !state.bindings.searchQuery.isEmpty else { return }
            recordBreadcrumb(.query(state.bindings.searchQuery))
        case .selectUser(let userID):
            actionsSubject.send(.presentUserProfile(userID: userID))
        case .selectRoom(let roomID):
            recordBreadcrumb(.room(roomID: roomID))
            actionsSubject.send(.presentRoom(roomID: roomID, eventID: nil))
        case .selectMessage(let roomID, let eventID):
            recordBreadcrumb(.room(roomID: roomID))
            actionsSubject.send(.presentRoom(roomID: roomID, eventID: eventID))
        case .removeBreadcrumb(let breadcrumb):
            removeBreadcrumb(breadcrumb)
        case .clearBreadcrumbs:
            userSettings.account.searchBreadcrumbs = []
        case .reachedTop:
            updateVisibleRange(edge: .top)
        case .reachedBottom:
            updateVisibleRange(edge: .bottom)
        case .reachedLastMessage:
            Task { await searchService.paginate() }
        case .cancel:
            actionsSubject.send(.cancel)
        }
    }
    
    // MARK: - Private
    
    private func updateFilter(for searchQuery: String) {
        // Supersede any in-flight queries so their results can't land after a newer one's.
        setQueryTask?.cancel()
        searchPeopleTask?.cancel()
        
        guard !searchQuery.isEmpty else {
            roomSummaryProvider.setFilter(.excludeAll)
            state.messages = []
            state.people = []
            setLoading(false)
            return
        }
        
        // Every section is searched at once. Room search is fast while people and message searches
        // are slow, so each updates its own section and loading flag without waiting for the others.
        setLoading(true)
        roomSummaryProvider.setFilter(.search(query: searchQuery))
        searchMessages(for: searchQuery)
        searchPeople(for: searchQuery)
    }
    
    private func searchMessages(for searchQuery: String) {
        setQueryTask = Task { [weak self] in
            // Debounce message queries; superseded keystrokes cancel this before it commits.
            try? await Task.sleep(for: .milliseconds(250))
            guard let self, !Task.isCancelled else { return }
            switch await searchService.setQuery(searchQuery) {
            case .success:
                guard !Task.isCancelled else { return }
                state.isLoadingMessages = searchService.paginationStatePublisher.value == .loading
            case .failure:
                guard !Task.isCancelled else { return }
                state.isLoadingMessages = false
                userIndicatorController.submitIndicator(.init(title: L10n.errorUnknown))
            }
        }
    }
    
    private func searchPeople(for searchQuery: String) {
        guard searchQuery.count >= Self.minimumPeopleQueryLength else {
            state.people = []
            state.isLoadingPeople = false
            return
        }
        
        searchPeopleTask = Task { [weak self] in
            // Debounce people queries, the user directory is a server request.
            try? await Task.sleep(for: .milliseconds(250))
            guard let self, !Task.isCancelled else { return }
            let result = await userDiscoveryService.searchProfiles(with: searchQuery)
            guard !Task.isCancelled else { return }
            
            state.isLoadingPeople = false
            switch result {
            case .success(let profiles):
                // Freeway never shows a user ID, so only people with a name are listed.
                state.people = profiles.filter { !($0.displayName ?? "").isEmpty }
            case .failure:
                state.people = []
            }
        }
    }
    
    private func makeBreadcrumbs(from storedBreadcrumbs: [SearchBreadcrumb]) -> [SearchScreenBreadcrumb] {
        storedBreadcrumbs.compactMap { breadcrumb in
            switch breadcrumb {
            case .query(let query):
                return .query(query)
            case .room(let roomID):
                // Drop rooms the user has since left or is only invited to, we've got nothing to show for them.
                guard let summary = clientProxy.roomSummaryForIdentifier(roomID), summary.isJoined else { return nil }
                return .room(SearchScreenRoom(summary))
            }
        }
    }
    
    /// Moves the breadcrumb to the top of the history, adding it if needed.
    private func recordBreadcrumb(_ breadcrumb: SearchBreadcrumb) {
        var breadcrumbs = userSettings.account.searchBreadcrumbs
        breadcrumbs.removeAll { $0 == breadcrumb }
        breadcrumbs.insert(breadcrumb, at: 0)
        
        userSettings.account.searchBreadcrumbs = Array(breadcrumbs.prefix(Self.maximumBreadcrumbCount))
    }
    
    private func removeBreadcrumb(_ breadcrumb: SearchScreenBreadcrumb) {
        let storedBreadcrumb: SearchBreadcrumb = switch breadcrumb {
        case .query(let query): .query(query)
        case .room(let room): .room(roomID: room.id)
        }
        userSettings.account.searchBreadcrumbs.removeAll { $0 == storedBreadcrumb }
    }
    
    private func setLoading(_ isLoading: Bool) {
        state.isLoadingPeople = isLoading
        state.isLoadingRooms = isLoading
        state.isLoadingMessages = isLoading
    }
    
    private func updateRooms(with summaries: [RoomSummary]) {
        // The list has caught up with the current filter, so we're no longer waiting on results.
        state.isLoadingRooms = false
        state.rooms = summaries.map(SearchScreenRoom.init)
    }
    
    /// The actual range values don't matter as long as they contain the lower
    /// or upper bounds. updateVisibleRange is a hybrid API that powers both
    /// sliding sync visible range update and list paginations.
    /// For lists other than the home screen one we don't care about visible ranges,
    /// we just need the respective bounds to be there to trigger a next page load or
    /// a reset to just one page.
    private func updateVisibleRange(edge: UIRectEdge) {
        switch edge {
        case .top:
            roomSummaryProvider.updateVisibleRange(0..<0)
        case .bottom:
            let roomCount = roomSummaryProvider.roomListPublisher.value.count
            roomSummaryProvider.updateVisibleRange(roomCount..<roomCount)
        default:
            break
        }
    }
}
