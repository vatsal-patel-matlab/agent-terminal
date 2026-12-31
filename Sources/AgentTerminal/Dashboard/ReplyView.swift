import AgentCore
import SwiftUI

/// Claude's answer, with its headings, lists and code.
struct ReplyView: View {
    let text: String

    private static let webSchemes = ["http", "https"]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(ReplyBlock.parse(text).enumerated()), id: \.offset) { _, block in
                view(block)
            }
        }
        .font(.system(size: 13.5))
        .lineSpacing(4)
        .foregroundStyle(Color(Theme.text))
        .tint(Color(Theme.accent))
        .textSelection(.enabled)
        // The text can come from anywhere, so a link opens a website and nothing else.
        .environment(\.openURL, OpenURLAction { url in
            Self.webSchemes.contains(url.scheme?.lowercased() ?? "") ? .systemAction : .discarded
        })
    }

    @ViewBuilder
    private func view(_ block: ReplyBlock) -> some View {
        switch block {
        case .heading(let text):
            Text(Self.styled(text)).fontWeight(.semibold).foregroundStyle(Color(DashboardLook.bright)).padding(.top, 4)
        case .paragraph(let text):
            Text(Self.styled(text))
        case .item(let marker, let level, let text):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(marker).foregroundStyle(Color(Theme.mutedText)).monospacedDigit()
                Text(Self.styled(text))
            }
            .padding(.leading, CGFloat(level) * 18)
        case .code(let text):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(text)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Color(DashboardLook.codeText))
                    .fixedSize()
                    .padding(12)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(Theme.window))
            .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
        }
    }

    private static func styled(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}
