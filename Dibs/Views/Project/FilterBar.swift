import SwiftUI

/// Search, filters and display options, above whichever layout is showing.
struct FilterBar: View {
    @Bindable var store: BoardStore
    var focus: FocusState<ProjectFocus?>.Binding
    var saveView: () -> Void

    @State private var isEditingFilter = false
    @State private var width: CGFloat = 1000

    /// Too narrow for one line: an iPhone, a split-screen iPad, or a Mac window with a card open.
    private var isCompact: Bool { width < 760 }
    private var height: CGFloat { isCompact ? 38 : 32 }
    private var activeFacets: [Facets.Facet] { store.availableFacets.filter { !(store.facets.selected[$0.key] ?? []).isEmpty } }
    private var hasChips: Bool { !store.view.filter.isEmpty || !activeFacets.isEmpty }
    private var isChanged: Bool { store.isFiltering || store.isViewChanged }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if isCompact {
                    searchField
                    filterMenu.labelStyle(.iconOnly)
                    displayMenu.labelStyle(.iconOnly)
                } else {
                    searchField.frame(width: 230)
                    filterMenu
                    chips
                    changes
                    displayMenu
                }
            }
            .padding(.horizontal, isCompact ? 14 : 0)
            // A narrow bar gets a second line only once there's a filter to show on it.
            if isCompact, hasChips || isChanged {
                HStack(spacing: 8) {
                    chips
                    changes
                }
                .padding(.trailing, 14)
            }
        }
        .padding(.horizontal, isCompact ? 0 : Space.page)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
        #if os(macOS)
        .controlSize(.large)
        #endif
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }

    /// Only the filters that are on. The rest wait in the Filter menu, so the bar says what's being shown and nothing else.
    private var chips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                if !store.view.filter.isEmpty { viewFilterChip }
                ForEach(activeFacets) { FacetChip(facet: $0, facets: $store.facets, height: height) }
            }
            .padding(.leading, isCompact ? 14 : 2)
            .padding(.trailing, 2)
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
    }

    /// Every way to filter, in one place.
    private var filterMenu: some View {
        Menu {
            ForEach(store.availableFacets) { facet in
                Menu { FacetChoices(facet: facet, facets: $store.facets) } label: { Label(facet.title, systemImage: facet.icon) }
            }
            Divider()
            Button(store.view.filter.isEmpty ? "Write a Filter…" : "Edit the View's Filter…", systemImage: "character.cursor.ibeam") { isEditingFilter = true }
        } label: {
            Label("Filter", systemImage: "line.3.horizontal.decrease")
        }
        .menuStyle(.button)
        .buttonStyle(.glass)
        .fixedSize()
        .help("Show only some cards")
        .popover(isPresented: $isEditingFilter) { filterEditor }
    }

    private var searchField: some View {
        HStack(spacing: Space.gap) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search or filter", text: $store.search)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .focused(focus, equals: .search)
                .onSubmit { focus.wrappedValue = .cards }
                .onKeyPress(.escape) {
                    focus.wrappedValue = .cards
                    return .handled
                }
                #if os(iOS)
                .textInputAutocapitalization(.never)
                .submitLabel(.done)
                #endif
                .help("Words from a title, a number like #12, or GitHub filters such as assignee:@me")
            if !store.search.isEmpty {
                Button("Clear search", systemImage: "xmark.circle.fill") { store.search = "" }
                    .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: isCompact ? 38 : 32)
        .glassEffect(.regular, in: .capsule)
    }

    /// What the view itself filters by, in GitHub's words.
    private var viewFilterChip: some View {
        FilterChip(removeTitle: "Remove the view's filter", height: height) { store.view.filter = "" } main: {
            Button { isEditingFilter = true } label: {
                Text(store.view.filter).font(.callout.monospaced()).lineLimit(1).frame(maxWidth: 220).fixedSize()
                    .padding(.leading, 12).frame(height: height).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("The view's own filter")
        }
    }

    private var filterEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("View filter").font(.headline)
            TextField("status:Ready -label:later", text: $store.view.filter, axis: .vertical)
                .font(.body.monospaced())
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
            Text("Uses the same words as filters on GitHub, such as `is:open`, `iteration:@current`, `no:assignee` or `(type:Bug or label:urgent)`.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(minWidth: 320, idealWidth: 380)
        .presentationCompactAdaptation(.popover)
    }

    @ViewBuilder private var changes: some View {
        if store.isFiltering || store.isViewChanged {
            HStack(spacing: 8) {
                Button("Reset") { store.resetView() }.buttonStyle(.glass).help("Go back to the view as saved")
                if store.project?.canEdit == true {
                    Button("Save View", action: saveView).buttonStyle(.glass)
                }
            }
            .fixedSize()
        }
    }

    private var displayMenu: some View {
        Menu {
            Picker("Layout", selection: $store.view.layout) {
                ForEach(SavedView.Layout.allCases, id: \.self) { Label($0.title, systemImage: $0.icon).tag($0) }
            }
            .pickerStyle(.inline)
            if store.view.layout == .board {
                fieldPicker("Columns", Binding { store.columnField?.id } set: { store.view.columnFieldID = $0 }, none: nil)
            } else {
                fieldPicker("Group by", $store.view.groupFieldID, none: "Nothing")
            }
            sortMenu
        } label: {
            Label("Display", systemImage: "slider.horizontal.3")
        }
        .menuStyle(.button)
        .buttonStyle(.glass)
        .fixedSize()
    }

    private func fieldPicker(_ title: String, _ selection: Binding<String?>, none: String?) -> some View {
        Picker(title, selection: selection) {
            if let none { Text(none).tag(String?.none) }
            ForEach(store.project?.fields.filter(\.canGroup) ?? []) { Text($0.name).tag(String?.some($0.id)) }
        }
        .pickerStyle(.menu)
    }

    private var sortMenu: some View {
        Menu("Sort by") {
            let current = store.view.sort.first
            Button { store.view.sort = [] } label: { checked("Project order", current == nil) }
            Divider()
            ForEach(store.project?.fields.filter { $0.kind != .unsupported } ?? []) { field in
                Button {
                    // Choosing the same field again turns the order around.
                    let ascending = current?.fieldID == field.id ? !(current?.ascending ?? false) : true
                    store.view.sort = [.init(fieldID: field.id, ascending: ascending)]
                } label: {
                    let isCurrent = current?.fieldID == field.id
                    checked(isCurrent ? "\(field.name) \(current?.ascending == true ? "↑" : "↓")" : field.name, isCurrent)
                }
            }
        }
    }

    @ViewBuilder private func checked(_ title: String, _ isOn: Bool) -> some View {
        if isOn { Label(title, systemImage: "checkmark") } else { Text(title) }
    }
}

/// A filter that's on: what it is, and a way to take it off.
private struct FilterChip<Main: View>: View {
    var removeTitle: String
    var height: CGFloat
    var remove: () -> Void
    @ViewBuilder var main: Main

    var body: some View {
        HStack(spacing: 0) {
            main
            Button(action: remove) {
                Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    .frame(width: 30, height: height).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(removeTitle)
            .help(removeTitle)
        }
        .glassEffect(.regular.interactive(), in: .capsule)
    }
}

/// One of the bar's filters with something chosen. Its menu changes the choice.
private struct FacetChip: View {
    var facet: Facets.Facet
    @Binding var facets: Facets
    var height: CGFloat

    private var selected: Set<String> { facets.selected[facet.key] ?? [] }

    private var title: String {
        let first = facet.choices.first { selected.contains($0.value) }?.title ?? "None"
        return selected.count == 1 ? "\(facet.title): \(first)" : "\(facet.title): \(selected.count)"
    }

    var body: some View {
        FilterChip(removeTitle: "Remove the \(facet.title.lowercased()) filter", height: height) { facets.selected[facet.key] = nil } main: {
            Menu { FacetChoices(facet: facet, facets: $facets) } label: {
                Label(title, systemImage: facet.icon).lineLimit(1).fontWeight(.medium).foregroundStyle(.tint)
                    .padding(.leading, 12).frame(height: height).contentShape(.rect)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
        }
    }
}

/// What one filter can be set to.
private struct FacetChoices: View {
    var facet: Facets.Facet
    @Binding var facets: Facets

    private var selected: Set<String> { facets.selected[facet.key] ?? [] }

    var body: some View {
        ForEach(facet.choices) { choice in toggle(choice.value, choice.title) }
        if facet.key != "is" {
            Divider()
            toggle(Facets.none, "None")
        }
        if !selected.isEmpty {
            Divider()
            Button("Clear") { facets.selected[facet.key] = nil }
        }
    }

    private func toggle(_ value: String, _ title: String) -> some View {
        Toggle(title, isOn: Binding { selected.contains(value) } set: { isOn in
            if isOn { facets.selected[facet.key, default: []].insert(value) } else { facets.selected[facet.key]?.remove(value) }
        })
        #if os(iOS)
        // Lets you tick several before closing the menu.
        .menuActionDismissBehavior(.disabled)
        #endif
    }
}
