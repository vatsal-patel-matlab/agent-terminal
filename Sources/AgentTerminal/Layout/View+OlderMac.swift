import SwiftUI

/// Looks that macOS 13 does not have. There the app works the same without them.
extension View {
    @ViewBuilder
    func hidesFocusRing() -> some View {
        if #available(macOS 14, *) { focusEffectDisabled() } else { self }
    }

    @ViewBuilder
    func bouncesOnlyWhenScrollable() -> some View {
        if #available(macOS 13.3, *) { scrollBounceBehavior(.basedOnSize) } else { self }
    }
}

/// Long text that shows its end first.
struct EndFirstScroll<Content: View>: View {
    /// The end comes into view again when this changes.
    let text: String
    @ViewBuilder let content: Content
    private let contentID = "content"

    var body: some View {
        if #available(macOS 14, *) {
            ScrollView { content }.defaultScrollAnchor(.bottom)
        } else {
            ScrollViewReader { scroll in
                ScrollView { content.id(contentID) }
                    .onAppear { scroll.scrollTo(contentID, anchor: .bottom) }
                    .onChange(of: text) { _ in scroll.scrollTo(contentID, anchor: .bottom) }
            }
        }
    }
}
