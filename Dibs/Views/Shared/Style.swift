import SwiftUI

// MARK: Tokens
// The few numbers every screen shares. A new radius, gap or tint should come from here, not be made up on the spot.

/// Corner radii. A shape inside another is rounder by less: a card's radius is its column's, less the gap between them.
enum Radius {
    /// Small things inside a row, such as a short bar on the roadmap.
    static let small: CGFloat = 6
    /// What highlights or is clicked: rows, fills and bars.
    static let control: CGFloat = 8
    /// A card, and a block inside a panel: code, a table, a picture.
    static let card: CGFloat = container - Space.inset
    /// What holds cards or floats above them: a board column, the comment box, a notice.
    static let container: CGFloat = 20
}

/// Gaps and padding. Everything sits on a 2-point grid, and these are the steps that have to agree across screens.
enum Space {
    /// An icon and its label.
    static let tight: CGFloat = 4
    /// Controls or cards beside each other.
    static let gap: CGFloat = 8
    /// Between a container's edge and the cards in it.
    static let inset: CGFloat = 10
    /// Inside a card.
    static let card: CGFloat = 12
    /// Between a screen's edge and what's on it.
    static let page: CGFloat = 16
}

/// How strongly the accent washes over something. Three strengths, so the same state looks the same on every screen.
enum Accent: Double {
    /// A band behind content, such as the current sprint's column.
    case faint = 0.07
    /// What's open or current: a row, a sidebar entry, a sprint, the card under the keyboard's cursor.
    case soft = 0.14
    /// A small target that has to be found at a glance: the table's cursor, or where a drop would land.
    case strong = 0.22

    /// The outline of what's open or under the cursor.
    static let outline: CGFloat = 2
}

extension ShapeStyle where Self == AnyShapeStyle {
    /// The accent at one of its strengths. `nil` is clear, so a state can switch it on and off.
    static func accent(_ strength: Accent?) -> AnyShapeStyle {
        strength.map { AnyShapeStyle(.tint.opacity($0.rawValue)) } ?? AnyShapeStyle(.clear)
    }
}

extension Color {
    /// GitHub names colors for fields and types ("GREEN") and writes label colors as hex ("0e8a16").
    init(gitHub name: String?) {
        switch name?.uppercased() {
        case "BLUE": self = .blue
        case "GREEN": self = .green
        case "YELLOW": self = .yellow
        case "ORANGE": self = .orange
        case "RED": self = .red
        case "PINK": self = .pink
        case "PURPLE": self = .purple
        case let hex? where hex.count == 6 && Int(hex, radix: 16) != nil:
            let value = Int(hex, radix: 16) ?? 0
            self.init(red: Double(value >> 16) / 255, green: Double(value >> 8 & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
        default: self = .gray
        }
    }

    #if os(macOS)
    static let page = Color(nsColor: .windowBackgroundColor)
    /// In dark mode a Mac's own color for this is darker than a window, which would sink cards into their columns.
    static let surface = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(white: 0.19, alpha: 1) : .controlBackgroundColor
    })
    #else
    static let page = Color(uiColor: .systemGroupedBackground)
    static let surface = Color(uiColor: .secondarySystemGroupedBackground)
    #endif
}

extension Font {
    /// Tags, counts and other small print. A Mac's caption is too small to read with ease.
    static var small: Font {
        #if os(macOS)
        .subheadline
        #else
        .caption
        #endif
    }
}

extension Card {
    var icon: String {
        switch (kind, state) {
        case (.issue, .open): "smallcircle.filled.circle"
        case (.issue, .notPlanned): "slash.circle"
        case (.issue, _): "checkmark.circle"
        case (.pullRequest, .merged): "arrow.triangle.merge"
        case (.pullRequest, _): "arrow.triangle.pull"
        case (.draft, _): "circle.dashed"
        case (.hidden, _): "lock"
        }
    }

    var iconColor: Color {
        switch state {
        case .open: kind == .draft || kind == .hidden ? .secondary : .green
        case .completed, .merged: .purple
        case .notPlanned: .secondary
        case .closed: .red
        }
    }

    var stateName: String {
        switch (kind, state) {
        case (.draft, _): "Draft"
        case (.hidden, _): "Hidden"
        case (_, .open): "Open"
        case (_, .completed): "Done"
        case (_, .notPlanned): "Not planned"
        case (_, .merged): "Merged"
        case (_, .closed): "Closed"
        }
    }
}

struct Avatar: View {
    var person: Person
    var size: CGFloat = 20

    var body: some View {
        AsyncImage(url: person.avatarUrl) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            Text(person.login.prefix(1).uppercased())
                .font(.system(size: size * 0.5, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(Color(hue: Double(person.login.unicodeScalars.reduce(0) { $0 + Int($1.value) } % 100) / 100, saturation: 0.5, brightness: 0.65))
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
        .accessibilityLabel(person.login)
    }
}

struct LabelTag: View {
    var label: CardLabel

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(Color(gitHub: label.color)).frame(width: 7, height: 7)
            Text(label.name).lineLimit(1)
        }
        .font(.small)
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .background(Color(gitHub: label.color).opacity(0.14), in: .capsule)
    }
}

/// A colored dot with a name, for statuses and types. A priority gets a flag, so what's urgent stands out from the dots around it.
struct OptionTag: View {
    var name: String
    var color: String?
    var isFlag = false

    var body: some View {
        HStack(spacing: isFlag ? 4 : 5) {
            if isFlag {
                Image(systemName: "flag.fill").imageScale(.small).foregroundStyle(Color(gitHub: color)).accessibilityHidden(true)
            } else {
                Circle().fill(Color(gitHub: color)).frame(width: 8, height: 8)
            }
            Text(name).lineLimit(1)
        }
    }
}

// MARK: Quiet values

/// A value that can be changed reads as plain words, and its fill shows only under the pointer or while it's in use.
/// A list of them then looks like what it says, not like a column of buttons. Glass is kept for what floats above the content.
struct QuietFill: ViewModifier {
    static let inset: CGFloat = 8
    #if os(macOS)
    static let height: CGFloat = 28
    #else
    /// Tall enough to tap.
    static let height: CGFloat = 44
    #endif

    var isActive = false
    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content
            .background(.quaternary.opacity(isActive ? 0.9 : isHovered && isEnabled ? 0.6 : 0), in: .rect(cornerRadius: Radius.control))
            .onHover { isHovered = $0 }
            // The words line up with the plain values around them. Only the fill reaches past.
            .padding(.leading, -Self.inset)
    }
}

extension View {
    /// Goes on what a quiet control shows, so all of it can be clicked.
    func quietLabel() -> some View {
        padding(.horizontal, QuietFill.inset).frame(minHeight: QuietFill.height).contentShape(.rect)
    }

    /// Goes on the control itself.
    func quietFill(isActive: Bool = false) -> some View { modifier(QuietFill(isActive: isActive)) }
}

/// Says there's more to choose from, without drawing a button around it.
struct QuietArrow: View {
    var body: some View {
        Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundStyle(.tertiary).accessibilityHidden(true)
    }
}

/// A menu that looks like its value.
struct QuietMenu<Items: View, Value: View>: View {
    @ViewBuilder var items: Items
    @ViewBuilder var value: Value

    var body: some View {
        Menu { items } label: {
            HStack(spacing: 6) { value; QuietArrow() }.quietLabel()
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .quietFill()
    }
}

/// Places items in rows, starting a new row when one is full.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    /// The room between rows, when it differs from the room between items.
    var lineSpacing: CGFloat?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let places = arrange(subviews, width: bounds.width).places
        for (view, place) in zip(subviews, places) {
            view.place(at: CGPoint(x: bounds.minX + place.minX, y: bounds.minY + place.minY), proposal: ProposedViewSize(place.size))
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (size: CGSize, places: [CGRect]) {
        var (x, y, rowHeight, widest) = (CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0))
        var places: [CGRect] = []
        var row = 0
        func centerRow() {
            for index in row..<places.count { places[index].origin.y += (rowHeight - places[index].height) / 2 }
            row = places.count
        }
        for view in subviews {
            var size = view.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            // The width given for placing can be a hair under the one that was measured, once it's rounded to whole pixels.
            // Without the allowance the last item then wraps onto a row nobody made room for.
            if x > 0, x + size.width > width + 1 {
                centerRow()
                (x, y) = (0, y + rowHeight + (lineSpacing ?? spacing))
                rowHeight = 0
            }
            places.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        centerRow()
        return (CGSize(width: widest, height: y + rowHeight), places)
    }
}

extension Double {
    /// "3" or "2.5"
    var short: String { formatted(.number.precision(.fractionLength(0...2))) }
}

extension Iteration {
    var dates: String { CalendarDay.formatted(from: start, to: lastDay) }
}

/// A thin bar that is truly empty at zero.
struct ProgressBar: View {
    var value: Double

    var body: some View {
        Capsule().fill(.quaternary)
            .overlay {
                GeometryReader { proxy in
                    if value > 0 {
                        Capsule().fill(value >= 1 ? AnyShapeStyle(.green) : AnyShapeStyle(.tint))
                            .frame(width: max(proxy.size.height, proxy.size.width * min(value, 1)))
                    }
                }
            }
            .frame(height: 5)
            .accessibilityRepresentation { ProgressView("Progress", value: min(max(value, 0), 1)) }
    }
}
