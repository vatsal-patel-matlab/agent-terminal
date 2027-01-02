import AgentCore
import SwiftUI

@MainActor
final class SaveLayoutModel: ObservableObject {
    struct Row: Identifiable {
        let id: PaneID
        let title: String
        let folder: String
        /// Always empty at first: what runs now is never guessed.
        var command = ""
    }

    @Published var name = ""
    @Published var rows: [Row]
    private let takenNames: Set<String>

    init(rows: [Row], takenNames: Set<String>) {
        self.rows = rows
        self.takenNames = takenNames
    }

    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var replaces: Bool { takenNames.contains(trimmedName) }
}

/// Asks for the name of a layout and what each of its terminals runs first.
struct SaveLayoutForm: View {
    private static let rowHeight: CGFloat = 66
    private static let rowsShown = 5

    @ObservedObject var model: SaveLayoutModel
    let onSave: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetTitle(symbol: "rectangle.badge.plus", title: "Save Layout")
            TextField("Name, such as Morning", text: $model.name)
                .inputFace()
                .accessibilityLabel("Name of the layout")
            Text("It keeps the splits, sizes and folders of this tab. Add what each terminal should run when you open it, or leave it empty.")
                .font(.system(size: 12))
                .foregroundStyle(Color(nsColor: Theme.mutedText))
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach($model.rows) { $row in paneRow($row) }
                }
            }
            .frame(height: CGFloat(min(model.rows.count, Self.rowsShown)) * Self.rowHeight)
            if model.replaces {
                Text("This replaces the layout that has this name now.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color(nsColor: Theme.statusPermission))
            }
            HStack {
                Button("Cancel", action: onCancel)
                    .buttonStyle(DashboardButtonStyle(kind: .quiet))
                    .keyboardShortcut(.cancelAction)
                Spacer()
                BlockedReason(text: model.trimmedName.isEmpty ? "Give it a name." : nil)
                Button(action: onSave) { ButtonFace(title: model.replaces ? "Replace" : "Save", shortcut: "↩") }
                    .buttonStyle(DashboardButtonStyle(kind: .accent))
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.trimmedName.isEmpty)
            }
        }
        .foregroundStyle(Color(nsColor: Theme.text))
        .padding(22)
        .frame(width: 480)
        .background(Color(nsColor: Theme.raised))
    }

    private func paneRow(_ row: Binding<SaveLayoutModel.Row>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("\(row.wrappedValue.title)   \((row.wrappedValue.folder as NSString).abbreviatingWithTildeInPath)")
                .font(.system(size: 12))
                .lineLimit(1)
                .truncationMode(.middle)
            TextField("Start command (optional)", text: row.command)
                .font(.system(size: 12, design: .monospaced))
                .inputFace(height: 28)
                .accessibilityLabel("Start command for \(row.wrappedValue.title)")
        }
        .frame(height: Self.rowHeight, alignment: .top)
    }
}
