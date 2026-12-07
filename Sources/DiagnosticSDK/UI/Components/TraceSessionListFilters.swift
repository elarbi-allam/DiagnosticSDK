import Foundation
import Combine

/// Shared HTTP status bucket filter for live and recorded trace lists.
enum TraceHTTPStatusFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case success2xx = "2xx"
    case redirect3xx = "3xx"
    case client4xx = "4xx"
    case server5xx = "5xx"
    case failed = "Failed"
    case pending = "—"

    var id: String { rawValue }

    func matches(_ status: Int?) -> Bool {
        switch self {
        case .all: return true
        case .pending: return status == nil
        case .success2xx: return (status ?? -1) >= 200 && (status ?? -1) < 300
        case .redirect3xx: return (status ?? -1) >= 300 && (status ?? -1) < 400
        case .client4xx: return (status ?? -1) >= 400 && (status ?? -1) < 500
        case .server5xx: return (status ?? -1) >= 500 && (status ?? -1) < 600
        case .failed: return status == 0
        }
    }
}

/// Shared HTTP method filter for live and recorded trace lists.
enum TraceHTTPMethodFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case patch = "PATCH"
    case delete = "DELETE"

    var id: String { rawValue }

    func matches(_ method: String) -> Bool {
        switch self {
        case .all: return true
        default: return method.uppercased() == rawValue
        }
    }
}

struct TraceListFilters: Equatable {
    var status: TraceHTTPStatusFilter = .all
    var method: TraceHTTPMethodFilter = .all
    var host: String?

    var activeFilterCount: Int {
        [status != .all, method != .all, host != nil].filter { $0 }.count
    }

    var hasActiveFilters: Bool {
        activeFilterCount > 0
    }

    func matches(_ interaction: DiagnosticSessionSnapshot.Interaction) -> Bool {
        status.matches(interaction.status)
            && method.matches(interaction.method)
            && (host == nil || TraceSessionListFiltering.host(of: interaction.url) == host)
    }
}

enum TraceSearchScope: Hashable {
    case urlOrMethod
    case body
    case headers
}

struct TraceSearchQuery: Hashable {
    static let bodyPrefix = "body:"
    static let headerPrefix = "header:"

    let scope: TraceSearchScope
    let term: String

    init(searchText: String) {
        let trimmedText = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if let bodyTerm = Self.term(of: trimmedText, afterPrefix: Self.bodyPrefix) {
            scope = .body
            term = bodyTerm
        } else if let headerTerm = Self.term(of: trimmedText, afterPrefix: Self.headerPrefix) {
            scope = .headers
            term = headerTerm
        } else {
            scope = .urlOrMethod
            term = trimmedText
        }
    }

    func matches(_ interaction: DiagnosticSessionSnapshot.Interaction, payload: () -> NetworkInteraction?) -> Bool {
        guard !term.isEmpty else { return true }
        switch scope {
        case .urlOrMethod:
            return contains(term, in: interaction.url) || contains(term, in: interaction.method)
        case .body:
            guard let payload = payload() else { return false }
            return [payload.request.bodyData, payload.response?.bodyData]
                .compactMap { $0 }
                .contains { contains(term, in: String(decoding: $0, as: UTF8.self)) }
        case .headers:
            guard let payload = payload() else { return false }
            return [payload.request.headers, payload.response?.headers]
                .compactMap { $0 }
                .contains { headers in headers.contains { contains(term, in: $0.key) || contains(term, in: $0.value) } }
        }
    }

    private func contains(_ term: String, in text: String) -> Bool {
        text.range(of: term, options: .caseInsensitive) != nil
    }

    private static func term(of text: String, afterPrefix prefix: String) -> String? {
        guard text.range(of: prefix, options: [.anchored, .caseInsensitive]) != nil else { return nil }
        return text.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
    }
}

final class TraceListFilteringCache: @unchecked Sendable {
    private struct SearchMatchKey: Hashable {
        let interactionID: String
        let status: Int?
        let responseBodySizeBytes: Int?
        let isPending: Bool
        let query: TraceSearchQuery
    }

    private let lock = NSLock()
    private var searchMatches: [SearchMatchKey: Bool] = [:]
    private var hostsByURL: [String: String?] = [:]
    private var lastQuery: TraceSearchQuery?

    func searchMatch(
        of interaction: DiagnosticSessionSnapshot.Interaction,
        query: TraceSearchQuery,
        evaluate: () -> Bool
    ) -> Bool {
        let key = SearchMatchKey(
            interactionID: interaction.id,
            status: interaction.status,
            responseBodySizeBytes: interaction.responseBodySizeBytes,
            isPending: interaction.isPending,
            query: query
        )
        lock.lock()
        if lastQuery != query {
            searchMatches.removeAll(keepingCapacity: true)
            lastQuery = query
        }
        if let cachedMatch = searchMatches[key] {
            lock.unlock()
            return cachedMatch
        }
        lock.unlock()
        let isMatching = evaluate()
        lock.lock()
        searchMatches[key] = isMatching
        lock.unlock()
        return isMatching
    }

    func host(of urlString: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        if let cachedHost = hostsByURL[urlString] {
            return cachedHost
        }
        let host = TraceSessionListFiltering.host(of: urlString)
        hostsByURL[urlString] = host
        return host
    }
}

struct TraceListFilteringResult: Equatable {
    static let empty = TraceListFilteringResult(matchingScreens: [], availableHosts: [])

    let matchingScreens: [DiagnosticSessionSnapshot.Screen]
    let availableHosts: [String]
}

enum TraceSessionListFiltering {
    private static let searchDebounceInterval: DispatchQueue.SchedulerTimeType.Stride = .milliseconds(250)

    /// Applies search + filters; returns screens with newest-first section order (matches live session).
    static func filteredScreens(
        snapshot: DiagnosticSessionSnapshot,
        searchQuery: TraceSearchQuery,
        filters: TraceListFilters,
        interactionPayload: (String) -> NetworkInteraction?,
        cache: TraceListFilteringCache = TraceListFilteringCache()
    ) -> [DiagnosticSessionSnapshot.Screen] {
        snapshot.screens.compactMap { screen in
            let filteredInteractions = screen.interactions.filter { interaction in
                guard filters.matches(interaction) else { return false }
                guard searchQuery.scope != .urlOrMethod else {
                    return searchQuery.matches(interaction, payload: { interactionPayload(interaction.id) })
                }
                return cache.searchMatch(of: interaction, query: searchQuery) {
                    searchQuery.matches(interaction, payload: { interactionPayload(interaction.id) })
                }
            }
            guard !filteredInteractions.isEmpty else { return nil }
            return DiagnosticSessionSnapshot.Screen(
                id: screen.id,
                name: screen.name,
                enteredAt: screen.enteredAt,
                exitedAt: screen.exitedAt,
                interactions: filteredInteractions
            )
        }
        .reversed()
    }

    static func filteringResult(
        of snapshot: DiagnosticSessionSnapshot?,
        searchText: String,
        filters: TraceListFilters,
        interactionPayload: (String) -> NetworkInteraction?,
        cache: TraceListFilteringCache = TraceListFilteringCache()
    ) -> TraceListFilteringResult {
        guard let snapshot else { return .empty }
        return TraceListFilteringResult(
            matchingScreens: filteredScreens(
                snapshot: snapshot,
                searchQuery: TraceSearchQuery(searchText: searchText),
                filters: filters,
                interactionPayload: interactionPayload,
                cache: cache
            ),
            availableHosts: hosts(in: snapshot, cache: cache)
        )
    }

    static func filteringResultPublisher(
        snapshots: AnyPublisher<DiagnosticSessionSnapshot?, Never>,
        searchTexts: AnyPublisher<String, Never>,
        filters: AnyPublisher<TraceListFilters, Never>,
        interactionPayload: @escaping @Sendable (String) -> NetworkInteraction?
    ) -> AnyPublisher<TraceListFilteringResult, Never> {
        let filteringQueue = DispatchQueue(label: "com.diagnosticsdk.tracelist.filtering", qos: .userInitiated)
        let cache = TraceListFilteringCache()
        let debouncedSearchTexts = searchTexts.first()
            .merge(with: searchTexts.dropFirst().debounce(for: searchDebounceInterval, scheduler: DispatchQueue.main))
            .removeDuplicates()
        return Publishers.CombineLatest3(snapshots, debouncedSearchTexts, filters.removeDuplicates())
            .dropFirst()
            .receive(on: filteringQueue)
            .map { snapshot, searchText, filters in
                filteringResult(of: snapshot, searchText: searchText, filters: filters, interactionPayload: interactionPayload, cache: cache)
            }
            .receive(on: DispatchQueue.main)
            .eraseToAnyPublisher()
    }

    static func requestCountTitle(visibleScreens: [DiagnosticSessionSnapshot.Screen], totalCount: Int, isFiltered: Bool) -> String {
        guard isFiltered else { return "Total Requests: \(totalCount)" }
        let visibleCount = visibleScreens.reduce(into: 0) { $0 += $1.interactions.count }
        return "Requests: \(visibleCount) / \(totalCount)"
    }

    static func hosts(in snapshot: DiagnosticSessionSnapshot, cache: TraceListFilteringCache = TraceListFilteringCache()) -> [String] {
        Set(snapshot.screens.flatMap(\.interactions).compactMap { cache.host(of: $0.url) })
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    static func host(of urlString: String) -> String? {
        URL(string: urlString)?.host
    }
}
