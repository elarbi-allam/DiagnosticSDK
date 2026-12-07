import SwiftUI

struct TraceListSearchBar: View {
    @Binding var searchText: String
    @Binding var filters: TraceListFilters
    let availableHosts: [String]

    @State private var isSearchFieldEditing = false

    private var searchScope: TraceSearchScope {
        TraceSearchQuery(searchText: searchText).scope
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                TraceSearchField(text: $searchText, isEditing: $isSearchFieldEditing)
                TraceFiltersMenu(filters: $filters, availableHosts: availableHosts)
            }

            if isSearchFieldEditing && searchText.isEmpty {
                TraceSearchPrefixSuggestions(onSelectPrefix: { searchText = $0 })
                    .transition(.opacity.combined(with: .move(edge: .top)))
            } else if searchScope != .urlOrMethod {
                Label(searchScope.explanation, systemImage: searchScope.symbolName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .transition(.opacity)
            }

            if filters.hasActiveFilters {
                TraceActiveFilterChips(filters: $filters)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 6)
        .animation(.easeInOut(duration: 0.2), value: isSearchFieldEditing && searchText.isEmpty)
        .animation(.easeInOut(duration: 0.2), value: searchScope)
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: filters)
        .background(Color(.systemGroupedBackground))
        .overlay(Divider(), alignment: .bottom)
    }
}

private struct TraceFiltersMenu: View {
    @Binding var filters: TraceListFilters
    let availableHosts: [String]

    var body: some View {
        Menu {
            Picker(verbatim: "Status", selection: $filters.status) {
                ForEach(TraceHTTPStatusFilter.allCases) { statusFilter in
                    Text(statusFilter.title).tag(statusFilter)
                }
            }
            .pickerStyle(.menu)

            Picker(verbatim: "Method", selection: $filters.method) {
                ForEach(TraceHTTPMethodFilter.allCases) { methodFilter in
                    Text(methodFilter.title).tag(methodFilter)
                }
            }
            .pickerStyle(.menu)

            if !availableHosts.isEmpty {
                Picker(verbatim: "Host", selection: $filters.host) {
                    Text(verbatim: "All hosts").tag(String?.none)
                    ForEach(availableHosts, id: \.self) { host in
                        Text(host).tag(String?.some(host))
                    }
                }
                .pickerStyle(.menu)
            }

            if filters.hasActiveFilters {
                Button(role: .destructive) {
                    filters = TraceListFilters()
                } label: {
                    Label(verbatim: "Reset Filters", systemImage: "xmark.circle")
                }
            }
        } label: {
            Image(systemName: filters.hasActiveFilters
                  ? "line.3.horizontal.decrease.circle.fill"
                  : "line.3.horizontal.decrease.circle")
                .font(.title2)
                .foregroundColor(.accentColor)
                .overlay(alignment: .topTrailing) {
                    if filters.hasActiveFilters {
                        Text(verbatim: "\(filters.activeFilterCount)")
                            .font(.caption2.weight(.bold))
                            .monospacedDigit()
                            .foregroundColor(.white)
                            .frame(minWidth: 16, minHeight: 16)
                            .background(Color.accentColor, in: Circle())
                            .offset(x: 6, y: -6)
                    }
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(verbatim: filters.hasActiveFilters ? "Filters, \(filters.activeFilterCount) active" : "Filters")
    }
}

private struct TraceSearchPrefixSuggestions: View {
    let onSelectPrefix: (String) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(verbatim: "Search in")
                .font(.caption)
                .foregroundStyle(.secondary)
            ForEach([TraceSearchScope.body, .headers], id: \.self) { scope in
                Button {
                    onSelectPrefix(scope.prefix)
                } label: {
                    Label(scope.prefix, systemImage: scope.symbolName)
                        .font(.caption.weight(.semibold).monospaced())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.accentColor.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)
                .foregroundColor(.accentColor)
                .accessibilityLabel(scope.explanation)
            }
        }
        .padding(.horizontal, 12)
    }
}

private struct TraceActiveFilterChips: View {
    @Binding var filters: TraceListFilters

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                if filters.status != .all {
                    TraceRemovableFilterChip(title: filters.status.title, tint: filters.status.filterColor) {
                        filters.status = .all
                    }
                }
                if filters.method != .all {
                    TraceRemovableFilterChip(
                        title: filters.method.title,
                        tint: ReplayHTTPMethodStyle.accentColor(for: filters.method.rawValue)
                    ) {
                        filters.method = .all
                    }
                }
                if let host = filters.host {
                    TraceRemovableFilterChip(title: host, tint: .indigo) {
                        filters.host = nil
                    }
                }
            }
            .padding(.horizontal, 12)
        }
    }
}

private struct TraceRemovableFilterChip: View {
    let title: String
    let tint: Color
    let onRemove: () -> Void

    var body: some View {
        Button(action: onRemove) {
            HStack(spacing: 4) {
                Text(title)
                    .lineLimit(1)
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
            }
            .font(.caption.weight(.semibold))
            .foregroundColor(tint)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(tint.opacity(0.14), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(verbatim: "Remove filter \(title)")
    }
}

struct TraceNoMatchingRequestsSection: View {
    let onReset: () -> Void

    var body: some View {
        Section {
            VStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.tertiary)
                Text(verbatim: "No requests match")
                    .font(.subheadline.weight(.semibold))
                Button(verbatim: "Reset Search and Filters", action: onReset)
                    .font(.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
        }
    }
}

private extension TraceSearchScope {
    var prefix: String {
        switch self {
        case .urlOrMethod: return ""
        case .body: return TraceSearchQuery.bodyPrefix
        case .headers: return TraceSearchQuery.headerPrefix
        }
    }

    var symbolName: String {
        switch self {
        case .urlOrMethod: return "link"
        case .body: return "curlybraces"
        case .headers: return "list.bullet.rectangle"
        }
    }

    var explanation: String {
        switch self {
        case .urlOrMethod: return "Searching URLs and methods"
        case .body: return "Searching request and response bodies"
        case .headers: return "Searching request and response headers"
        }
    }
}

private extension TraceHTTPStatusFilter {
    var title: String {
        switch self {
        case .all: return "All statuses"
        case .pending: return "Pending"
        default: return rawValue
        }
    }

    var filterColor: Color {
        switch self {
        case .all: return .gray
        case .pending: return .gray
        case .success2xx: return .green
        case .redirect3xx: return .blue
        case .client4xx: return .orange
        case .server5xx, .failed: return .red
        }
    }
}

private extension TraceHTTPMethodFilter {
    var title: String {
        self == .all ? "All methods" : rawValue
    }
}
