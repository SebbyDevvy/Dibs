import SwiftUI

struct NoticeBar: View {
    var icon: String
    var text: String
    var action: (title: String, run: () -> Void)?
    var dismiss: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
            Text(text).font(.callout).textSelection(.enabled)
            if let action { Button(action.title, action: action.run).buttonStyle(.borderedProminent) }
            if let dismiss {
                Button("Dismiss", systemImage: "xmark", action: dismiss).labelStyle(.iconOnly).buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .glassEffect(.regular, in: .rect(cornerRadius: Radius.container))
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
    }
}
