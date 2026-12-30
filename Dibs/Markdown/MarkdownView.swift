import SwiftUI

struct MarkdownView: View {
    var source: String
    var repository: String?
    /// GitHub's own rendering of the same text, for private images.
    var html = ""
    /// Called with the whole text after a checkbox is changed. Without it, checkboxes can't be changed.
    var onChange: ((String) -> Void)?

    var body: some View {
        let document = MarkdownDocument(source, repository: repository)
        let toggle: ((Int) -> Void)? = onChange.map { onChange in
            { index in
                if let new = MarkdownSource.toggleTask(index, of: document.taskCount, in: source) { onChange(new) }
            }
        }
        BlockStack(blocks: document.blocks, toggle: toggle, images: MarkdownSource.signedImages(in: html))
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
    }
}

private struct BlockStack: View {
    var blocks: [MarkdownDocument.Block]
    var toggle: ((Int) -> Void)?
    var images: [String: URL]
    var spacing: CGFloat = 12

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                BlockView(block: block, toggle: toggle, images: images)
            }
        }
    }
}

private struct BlockView: View {
    var block: MarkdownDocument.Block
    var toggle: ((Int) -> Void)?
    var images: [String: URL]

    var body: some View {
        switch block {
        case .paragraph(let text):
            Text(text.withCodeBackground).fixedSize(horizontal: false, vertical: true)
        case .heading(let level, let text):
            Text(text.withCodeBackground)
                .font(level == 1 ? .title2.bold() : level == 2 ? .title3.bold() : .headline)
                .padding(.top, level < 3 ? 8 : 4)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
        case .image(let url, let description):
            RemoteImage(url: MarkdownSource.resolve(url, with: images), description: description)
        case .code(let code, _):
            ScrollView(.horizontal) {
                Text(code).font(.callout.monospaced()).padding(12)
            }
            .scrollIndicators(.hidden)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: Radius.card))
        case .quote(let blocks, let alert):
            VStack(alignment: .leading, spacing: 8) {
                if let alert {
                    Label(alert.title, systemImage: alert.icon).font(.callout.weight(.semibold)).foregroundStyle(alert.color)
                }
                BlockStack(blocks: blocks, toggle: toggle, images: images).foregroundStyle(alert == nil ? .secondary : .primary)
            }
            .padding(.leading, 14)
            .overlay(alignment: .leading) {
                Capsule().fill(alert?.color ?? .secondary.opacity(0.4)).frame(width: 3)
            }
        case .list(let items):
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    ItemView(item: item, toggle: toggle, images: images)
                }
            }
        case .table(let header, let rows, let alignments):
            TableView(header: header, rows: rows, alignments: alignments)
        case .rule:
            Divider().padding(.vertical, 4)
        }
    }
}

private struct ItemView: View {
    var item: MarkdownDocument.Item
    var toggle: ((Int) -> Void)?
    var images: [String: URL]

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            marker
            BlockStack(blocks: item.blocks, toggle: toggle, images: images, spacing: 6)
        }
    }

    @ViewBuilder private var marker: some View {
        if let isChecked = item.isChecked {
            Button {
                if let index = item.taskIndex { toggle?(index) }
            } label: {
                Image(systemName: isChecked ? "checkmark.square.fill" : "square")
                    .foregroundStyle(isChecked ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(toggle == nil)
            .accessibilityLabel(isChecked ? "Done" : "Not done")
        } else if let ordinal = item.ordinal {
            Text("\(ordinal).").monospacedDigit().foregroundStyle(.secondary)
        } else {
            Text("•").foregroundStyle(.secondary).accessibilityHidden(true)
        }
    }
}

private struct TableView: View {
    var header: [AttributedString]
    var rows: [[AttributedString]]
    var alignments: [MarkdownDocument.Alignment]

    var body: some View {
        ScrollView(.horizontal) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                row(header).fontWeight(.semibold).background(.quaternary.opacity(0.5))
                ForEach(Array(rows.enumerated()), id: \.offset) { _, cells in
                    Divider()
                    row(cells)
                }
            }
            .clipShape(.rect(cornerRadius: Radius.card))
            .overlay { RoundedRectangle(cornerRadius: Radius.card).strokeBorder(.separator) }
        }
        .scrollIndicators(.hidden)
    }

    private func row(_ cells: [AttributedString]) -> some View {
        GridRow {
            ForEach(Array(cells.enumerated()), id: \.offset) { index, cell in
                Text(cell.withCodeBackground)
                    .frame(maxWidth: 280, alignment: .leading)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .gridColumnAlignment(alignment(index))
            }
        }
    }

    private func alignment(_ column: Int) -> HorizontalAlignment {
        switch alignments.indices.contains(column) ? alignments[column] : .leading {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }
}

private struct RemoteImage: View {
    var url: URL
    var description: String

    var body: some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image.resizable().scaledToFit().frame(maxHeight: 420).clipShape(.rect(cornerRadius: Radius.card))
                    .accessibilityLabel(description)
            case .failure:
                Link(destination: url) { Label(description.isEmpty ? "Open image" : description, systemImage: "photo") }
            default:
                RoundedRectangle(cornerRadius: Radius.card).fill(.quaternary).frame(height: 140).overlay { ProgressView() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private extension AttributedString {
    var withCodeBackground: AttributedString {
        var text = self
        for run in runs where run.inlinePresentationIntent?.contains(.code) == true {
            text[run.range].backgroundColor = .secondary.opacity(0.16)
        }
        return text
    }
}

private extension MarkdownDocument.Alert {
    var title: String { rawValue.capitalized }

    var icon: String {
        switch self {
        case .note: "info.circle"
        case .tip: "lightbulb"
        case .important: "exclamationmark.bubble"
        case .warning: "exclamationmark.triangle"
        case .caution: "exclamationmark.octagon"
        }
    }

    var color: Color {
        switch self {
        case .note: .blue
        case .tip: .green
        case .important: .purple
        case .warning: .orange
        case .caution: .red
        }
    }
}
