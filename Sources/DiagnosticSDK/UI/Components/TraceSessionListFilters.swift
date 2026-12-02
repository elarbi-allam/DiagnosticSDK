import Foundation
import Combine

/// Shared HTTP status bucket filter for live and recorded trace lists.
enum TraceHTTPStatusFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case success2xx = "2xx"
    case redirect3xx = "3xx"
    case client4xx = "4xx"
    case server5xx = "5xx"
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

enum TraceSearchScope: Equatable {
    case urlOrMethod
    case body
    case headers
}

struct TraceSearchQuery: Equatable {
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
        interactionPayload: (String) -> NetworkInteraction?
    ) -> [DiagnosticSessionSnapshot.Screen] {
        snapshot.screens.compactMap { screen in
            let filteredInteractions = screen.interactions.filter { interaction in
                filters.matches(interaction) && searchQuery.matches(interaction, payload: { interactionPayload(interaction.id) })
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
        interactionPayload: (String) -> NetworkInteraction?
    ) -> TraceListFilteringResult {
        guard let snapshot else { return .empty }
        return TraceListFilteringResult(
            matchingScreens: filteredScreens(
                snapshot: snapshot,
                searchQuery: TraceSearchQuery(searchText: searchText),
                filters: filters,
                interactionPayload: interactionPayload
            ),
            availableHosts: hosts(in: snapshot)
        )
    }

    static func filteringResultPublisher(
        snapshots: AnyPublisher<DiagnosticSessionSnapshot?, Never>,
        searchTexts: AnyPublisher<String, Never>,
        filters: AnyPublisher<TraceListFilters, Never>,
        interactionPayload: @escaping @Sendable (String) -> NetworkInteraction?
    ) -> AnyPublisher<TraceListFilteringResult, Never> {
        let filteringQueue = DispatchQueue(label: "com.diagnosticsdk.tracelist.filtering", qos: .userInitiated)
        let debouncedSearchTexts = searchTexts.first()
            .merge(with: searchTexts.dropFirst().debounce(for: searchDebounceInterval, scheduler: DispatchQueue.main))
            .removeDuplicates()
        return Publishers.CombineLatest3(snapshots, debouncedSearchTexts, filters.removeDuplicates())
            .dropFirst()
            .receive(on: filteringQueue)
            .map { snapshot, searchText, filters in
                filteringResult(of: snapshot, searchText: searchText, filters: filters, interactionPayload: interactionPayload)
            }
            .receive(on: DispatchQueue.main)
            .eraseToAnyPublisher()
    }

    static func hosts(in snapshot: DiagnosticSessionSnapshot) -> [String] {
        Set(snapshot.screens.flatMap(\.interactions).compactMap { host(of: $0.url) })
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    static func host(of urlString: String) -> String? {
        URL(string: urlString)?.host
    }
}
