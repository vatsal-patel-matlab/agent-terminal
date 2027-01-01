import AgentCore
import AppKit
import SwiftUI

/// Asks for the name of a layout and what each of its terminals runs first.
@MainActor
final class SaveLayoutSheet {
    private var sheet: NSWindow?
    private weak var parent: NSWindow?

    func present(
        on window: NSWindow, rows: [SaveLayoutModel.Row], takenNames: Set<String>,
        onSave: @escaping (String, [SaveLayoutModel.Row]) -> Void
    ) {
        close()
        parent = window
        let model = SaveLayoutModel(rows: rows, takenNames: takenNames)
        let form = SaveLayoutForm(
            model: model,
            onSave: { [weak self] in
                self?.close()
                onSave(model.trimmedName, model.rows)
            },
            onCancel: { [weak self] in self?.close() }
        )
        let sheet = NSWindow(contentViewController: NSHostingController(rootView: form))
        sheet.styleMask = [.titled]
        self.sheet = sheet
        window.beginSheet(sheet)
    }

    private func close() {
        guard let sheet, let parent else { return }
        parent.endSheet(sheet)
        self.sheet = nil
    }
}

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

private struct SaveLayoutForm: View {
    private static let rowHeight: CGFloat = 62
    private static let rowsShown = 5

    @ObservedObject var model: SaveLayoutModel
    let onSave: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Save Layout")
                .font(.system(size: 16, weight: .semibold))
            TextField("Name, such as Morning", text: $model.name)
                .textFieldStyle(.roundedBorder)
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
                Button(model.replaces ? "Replace" : "Save", action: onSave)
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
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
                .accessibilityLabel("Start command for \(row.wrappedValue.title)")
        }
        .frame(height: Self.rowHeight, alignment: .top)
    }
}
