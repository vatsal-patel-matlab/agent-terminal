import SwiftUI

/// Something that went wrong. All of it can be read and copied.
struct ProblemBox: View {
    let text: String
    /// Nil when the problem goes away by itself.
    var onClose: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(Color(Theme.statusFailed)).accessibilityLabel("Problem")
            ScrollView {
                Text(text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 110)
            .fixedSize(horizontal: false, vertical: true)
            if let onClose { RowButton(symbol: "xmark", label: "Hide this problem", press: onClose) }
        }
        .font(.system(size: 12))
        .foregroundStyle(Color(Theme.text))
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(Theme.statusFailed).opacity(0.10))
    }
}
