import SwiftUI

/// A page without content: what it is for, and the one thing to do next.
struct EmptyPage<Actions: View>: View {
    let symbol: String
    let title: String
    var text: String?
    var tint: NSColor = Theme.mutedText
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(spacing: 6) {
            Tile(symbol: symbol, size: 44, tint: tint).padding(.bottom, 8)
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color(Theme.text))
            if let text {
                Text(text)
                    .font(.system(size: 13))
                    .lineSpacing(3)
                    .foregroundStyle(Color(Theme.mutedText))
                    .fixedSize(horizontal: false, vertical: true)
            }
            actions.padding(.top, 12)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 380)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension EmptyPage where Actions == EmptyView {
    init(symbol: String, title: String, text: String? = nil, tint: NSColor = Theme.mutedText) {
        self.init(symbol: symbol, title: title, text: text, tint: tint) { EmptyView() }
    }
}
