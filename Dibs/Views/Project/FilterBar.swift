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

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if isCompact {
                HStack(spacing: 8) {
                    searchField
                    displayMenu.labelStyle(.iconOnly)
                }
                .padding(.horizontal, 14)
            }
            HStack(spacing: 8) {
                if !isCompact { searchField.frame(width: 230) }
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        viewFilterChip
                        ForEach(store.availableFacets) { FacetMenu(facet: $0, facets: $store.facets) }
                    }
                    .padding(.horizontal, isCompact ? 14 : 2)
                    .padding(.vertical, 3)
                }
                .scrollIndicators(.hidden)
                if !isCompact {
                    changes
                    displayMenu
                }
            }
            if isCompact, store.isFiltering || store.isViewChanged { changes.padding(.horizontal, 14) }
        }
        .padding(.horizontal, isCompact ? 0 : 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
        #if os(macOS)
        .controlSize(.large)
        #endif
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }

    private var searchField: some View {
        HStack(spacing: 7) {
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

    /// What the view itself filters by, which can be changed too.
    @ViewBuilder private var viewFilterChip: some View {
        Button { isEditingFilter = true } label: {
            Label(store.view.filter.isEmpty ? "Filter" : store.view.filter, systemImage: "line.3.horizontal.decrease")
                .lineLimit(1)
                .frame(maxWidth: 220)
                .fixedSize()
        }
        .buttonStyle(.glass)
        .help("The view's own filter")
        .popover(isPresented: $isEditingFilter) {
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

private struct FacetMenu: View {
    var facet: Facets.Facet
    @Binding var facets: Facets

    private var selected: Set<String> { facets.selected[facet.key] ?? [] }

    private var title: String {
        guard let first = facet.choices.first(where: { selected.contains($0.value) })?.title ?? (selected.isEmpty ? nil : "None") else { return facet.title }
        return selected.count == 1 ? "\(facet.title): \(first)" : "\(facet.title): \(selected.count)"
    }

    var body: some View {
        if selected.isEmpty {
            menu.buttonStyle(.glass)
        } else {
            menu.buttonStyle(.glassProminent)
        }
    }

    private var menu: some View {
        Menu {
            ForEach(facet.choices) { choice in toggle(choice.value, choice.title) }
            if facet.key != "is" {
                Divider()
                toggle(Facets.none, "None")
            }
            if !selected.isEmpty {
                Divider()
                Button("Clear") { facets.selected[facet.key] = nil }
            }
        } label: {
            Label(title, systemImage: facet.icon).fixedSize()
        }
        .menuStyle(.button)
        #if os(iOS)
        // Lets you tick several before closing the menu.
        .menuActionDismissBehavior(.disabled)
        #endif
    }

    private func toggle(_ value: String, _ title: String) -> some View {
        Toggle(title, isOn: Binding { selected.contains(value) } set: { isOn in
            if isOn { facets.selected[facet.key, default: []].insert(value) } else { facets.selected[facet.key]?.remove(value) }
        })
    }
}
