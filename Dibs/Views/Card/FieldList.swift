import SwiftUI

/// The card's values, one per line. Each opens the right way to change it.
struct FieldList: View {
    var store: BoardStore
    var project: Project
    var card: Card

    @State private var info: RepositoryInfo?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(project.editableFields.filter { card.canEdit($0) || card.values[$0.id] != nil }) { field in
                FieldRow(name: field.name) { value(field) }
            }
            if card.kind == .issue, let types = info?.types, !types.isEmpty { FieldRow(name: "Type") { typeMenu(types) } }
            if card.kind != .hidden {
                FieldRow(name: "Assignees") {
                    MultiPicker(
                        title: "Assignees", selected: card.assignees, choices: info?.people ?? card.assignees, canEdit: canEdit, name: \.login,
                        change: { store.apply(.assignees($0), to: card.id) }
                    ) { person in
                        HStack(spacing: 6) { Avatar(person: person); Text(person.login).lineLimit(1) }
                    }
                }
            }
            if card.kind == .issue || card.kind == .pullRequest {
                FieldRow(name: "Labels") {
                    MultiPicker(
                        title: "Labels", selected: card.labels, choices: info?.labels ?? card.labels, canEdit: canEdit && card.kind == .issue, name: \.name,
                        change: { store.apply(.labels($0), to: card.id) }
                    ) { LabelTag(label: $0) }
                }
            }
            if let milestone = card.milestone { FieldRow(name: "Milestone") { Text(milestone) } }
            if let parent = card.parent {
                FieldRow(name: "Parent") {
                    let target = store.card(contentID: parent.id)
                    Button(parent.title) { store.openCardID = target?.id }
                        .buttonStyle(.plain).foregroundStyle(.tint).lineLimit(2).disabled(target == nil)
                }
            }
        }
        .task(id: card.repository) {
            // A draft has no repository, but it can be assigned to anyone who can work on the project's.
            guard let name = card.repository ?? project.repositories.first else { return }
            info = try? await store.repository(name)
        }
    }

    private var canEdit: Bool { project.canEdit && card.canEditContent }

    @ViewBuilder private func value(_ field: Field) -> some View {
        if project.canEdit, card.canEdit(field) {
            switch field.kind {
            case .singleSelect, .iteration:
                Menu { FieldChoices(store: store, card: card, field: field) } label: { FieldText(card: card, field: field) }
                    .menuStyle(.button).buttonStyle(.glass).fixedSize()
            case .number:
                NumberField(value: card.number(in: field)) { store.apply(.field(field.id, $0.map(FieldValue.number)), to: card.id) }
            case .date:
                DateButton(day: card.date(in: field)) { store.apply(.field(field.id, $0.map(FieldValue.date)), to: card.id) }
            case .text:
                WordsField(text: words(field)) { store.apply(.field(field.id, $0.isEmpty ? nil : .text($0)), to: card.id) }
            default: EmptyView()
            }
        } else {
            FieldText(card: card, field: field)
        }
    }

    private func words(_ field: Field) -> String {
        if case .text(let text) = card.values[field.id] { text } else { "" }
    }

    private func typeMenu(_ types: [IssueType]) -> some View {
        Menu {
            ForEach(types) { type in Button(type.name) { store.apply(.type(type), to: card.id) } }
            if card.type != nil {
                Divider()
                Button("Clear") { store.apply(.type(nil), to: card.id) }
            }
        } label: {
            if let type = card.type { OptionTag(name: type.name, color: type.color) } else { Text("None").foregroundStyle(.secondary) }
        }
        .menuStyle(.button).buttonStyle(.glass).fixedSize().disabled(!canEdit)
    }
}

/// A field's value, or "None".
private struct FieldText: View {
    var card: Card
    var field: Field

    var body: some View {
        if card.values[field.id] == nil { Text("None").foregroundStyle(.secondary) } else { FieldCell(card: card, field: field) }
    }
}

struct FieldRow<Value: View>: View {
    var name: String
    @ViewBuilder var value: Value
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        // Very large text needs the whole width, so the name goes above its value.
        let isStacked = textSize.isAccessibilitySize
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        layout {
            Text(name).foregroundStyle(.secondary).lineLimit(1).frame(width: isStacked ? nil : 104, alignment: .leading)
            value.frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.callout)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(name)
    }
}

/// Saves when you're done typing, not on every key.
struct NumberField: View {
    var value: Double?
    var change: (Double?) -> Void
    @State private var number: Double?
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("None", value: $number, format: .number.precision(.fractionLength(0...2)))
            .textFieldStyle(.roundedBorder)
            #if os(iOS)
            .keyboardType(.decimalPad)
            #endif
            .frame(width: 90)
            .focused($isFocused)
            .onAppear { number = value }
            .onChange(of: value) { if !isFocused { number = value } }
            .onChange(of: isFocused) { if !isFocused { save() } }
            .onSubmit(save)
    }

    private func save() { if number != value { change(number) } }
}

private struct WordsField: View {
    var text: String
    var change: (String) -> Void
    @State private var draft = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("None", text: $draft)
            .textFieldStyle(.roundedBorder)
            .focused($isFocused)
            .onAppear { draft = text }
            .onChange(of: text) { if !isFocused { draft = text } }
            .onChange(of: isFocused) { if !isFocused { save() } }
            .onSubmit(save)
    }

    private func save() { if draft != text { change(draft) } }
}

struct DateButton: View {
    var day: CalendarDay?
    var change: (CalendarDay?) -> Void
    @State private var isPicking = false

    var body: some View {
        Button { isPicking = true } label: {
            if let day { Text(day.formatted()) } else { Text("None").foregroundStyle(.secondary) }
        }
        .buttonStyle(.glass)
        .popover(isPresented: $isPicking) {
            VStack {
                DatePicker(
                    "Date", selection: Binding { day?.localDate ?? .now } set: { change(CalendarDay($0)) }, displayedComponents: .date
                )
                .datePickerStyle(.graphical)
                .labelsHidden()
                if day != nil {
                    Button("Clear") {
                        change(nil)
                        isPicking = false
                    }
                    .buttonStyle(.glass)
                }
            }
            .padding()
            .frame(minWidth: 280)
            .presentationCompactAdaptation(.popover)
        }
    }
}

/// Shows what's chosen, and a searchable list to change it.
struct MultiPicker<Item: Identifiable & Hashable, Tag: View>: View {
    var title: String
    var selected: [Item]
    var choices: [Item]
    var canEdit: Bool
    var name: (Item) -> String
    var change: ([Item]) -> Void
    @ViewBuilder var tag: (Item) -> Tag

    @State private var isPicking = false
    @State private var search = ""

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            FlowLayout {
                ForEach(selected) { tag($0) }
                if canEdit {
                    Button { isPicking = true } label: {
                        if selected.isEmpty { Text("Add") } else { Image(systemName: "pencil").accessibilityLabel("Change \(title.lowercased())") }
                    }
                    .buttonStyle(.glass)
                    .popover(isPresented: $isPicking) { list }
                } else if selected.isEmpty {
                    Text("None").foregroundStyle(.secondary)
                }
            }
        }
    }

    private var found: [Item] { search.isEmpty ? choices : choices.filter { name($0).localizedStandardContains(search) } }

    private var list: some View {
        VStack(spacing: 0) {
            TextField("Search \(title.lowercased())", text: $search).textFieldStyle(.roundedBorder).autocorrectionDisabled().padding(12)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(found) { item in
                        let isOn = selected.contains { $0.id == item.id }
                        Button { change(isOn ? selected.filter { $0.id != item.id } : selected + [item]) } label: {
                            HStack {
                                tag(item)
                                Spacer()
                                if isOn { Image(systemName: "checkmark").foregroundStyle(.tint) }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                    if found.isEmpty { Text("Nothing found").foregroundStyle(.secondary).padding(14) }
                }
            }
        }
        .frame(minWidth: 270, idealWidth: 290, minHeight: 280, idealHeight: 360)
        .presentationCompactAdaptation(.popover)
    }
}
