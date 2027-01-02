import AgentCore
import AppKit
import SwiftUI

/// Choose, copy, edit and delete themes.
struct ThemeSettingsSection: View {
    @ObservedObject var settings: SettingsStore
    @State private var asksDelete = false

    private var shown: AppSettings { settings.settings }
    /// The theme on screen now.
    private var theme: ThemePalette { Theme.palette }

    var body: some View {
        Section("Theme") {
            Toggle("Follow the Mac's light and dark", isOn: settings.binding(\.followsMac))
            if shown.followsMac {
                ThemeGrid(title: "When the Mac is light", themes: shown.themes, chosen: settings.binding(\.lightTheme))
                ThemeGrid(title: "When the Mac is dark", themes: shown.themes, chosen: settings.binding(\.darkTheme))
            } else {
                ThemeGrid(title: nil, themes: shown.themes, chosen: settings.binding(\.theme))
            }
            if !Theme.redrawsOpenPages {
                SettingsNote("On this version of macOS, pages that are open keep their old colours until you start the app again.")
            }
            if !theme.isReadable {
                Label(
                    "\(theme.shownName) is hard to read: its text and background are too much alike.",
                    systemImage: "exclamationmark.triangle"
                )
                .foregroundStyle(Color(Theme.statusPermission))
            }
            HStack {
                Button("Copy This Theme and Edit It") {
                    settings.update { $0.copyTheme(newID: UUID().uuidString, macIsDark: Theme.macIsDark) }
                }
                if shown.isCustom(theme.id) {
                    Button("Delete Theme…", role: .destructive) { asksDelete = true }
                        .confirmationDialog("Delete the theme \(theme.shownName)?", isPresented: $asksDelete) {
                            Button("Delete", role: .destructive) { settings.update { $0.deleteTheme(theme.id) } }
                        }
                }
            }
        }
        if shown.isCustom(theme.id) { ThemeEditor(settings: settings, theme: theme) }
    }
}

private struct ThemeGrid: View {
    let title: String?
    let themes: [ThemePalette]
    @Binding var chosen: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title { Text(title) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 116), spacing: 2)], alignment: .leading, spacing: 2) {
                ForEach(themes) { theme in
                    Button { chosen = theme.id } label: { ThemePreview(theme: theme, isChosen: theme.id == chosen) }
                        .buttonStyle(.plain)
                        .focusable()
                        .accessibilityLabel(
                            [title, theme.shownName, theme.isReadable ? nil : "hard to read"].compactMap { $0 }.joined(separator: ", ")
                        )
                        .accessibilityAddTraits(theme.id == chosen ? [.isSelected] : [])
                }
            }
            // The pictures stay in line with the title.
            .padding(.horizontal, -ThemePreview.inset)
        }
        .padding(.vertical, 4)
    }
}

/// A small terminal in the colours of the theme.
private struct ThemePreview: View {
    let theme: ThemePalette
    let isChosen: Bool

    /// Room for the hover fill around the picture.
    static let inset: CGFloat = 4

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 3) {
                    Text("$ claude").foregroundStyle(Color(theme.text))
                    Rectangle().fill(Color(theme.cursor)).frame(width: 5, height: 11)
                }
                .font(.system(size: 10, design: .monospaced))
                HStack(spacing: 3) {
                    ForEach(1 ..< 7) { index in
                        Circle().fill(Color(theme.ansi[index])).frame(width: 8, height: 8)
                    }
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(theme.terminal))
            .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.controlRadius)
                    .strokeBorder(Color(isChosen ? Theme.accentText : Theme.hairline), lineWidth: isChosen ? 2 : 1)
            }
            HStack(spacing: 4) {
                if isChosen { Image(systemName: "checkmark") }
                Text(theme.shownName).lineLimit(1)
                if !theme.isReadable { Image(systemName: "exclamationmark.triangle") }
            }
            .font(.system(size: 11, weight: isChosen ? .semibold : .regular))
        }
        .padding(Self.inset)
        .hoverFace(radius: Theme.cardRadius)
    }
}

/// The colours of one theme of the user. The others are made from these, so they always fit.
private struct ThemeEditor: View {
    private static let colorNames = ["Black", "Red", "Green", "Yellow", "Blue", "Magenta", "Cyan", "White"]

    @ObservedObject var settings: SettingsStore
    let theme: ThemePalette

    var body: some View {
        Section("Edit \(theme.shownName)") {
            TextField("Name", text: Binding(get: { theme.name }, set: { name in edit { $0.name = name } }))
            color("Background", theme.terminal) { $0.setBackground($1) }
            color("Text", theme.text) { $0.setText($1) }
            color("Cursor", theme.cursor) { $0.cursor = $1 }
            color("Selected text", theme.selection) { $0.selection = $1 }
            color("Buttons and highlights", theme.accent) { $0.setAccent($1) }
            LabeledContent("Terminal colours") { swatches }
        }
    }

    private var swatches: some View {
        Grid(horizontalSpacing: 4, verticalSpacing: 4) {
            ForEach([0, Self.colorNames.count], id: \.self) { start in
                GridRow {
                    ForEach(Self.colorNames.indices, id: \.self) { index in
                        let name = (start == 0 ? "" : "Bright ") + Self.colorNames[index]
                        color(name, theme.ansi[start + index]) { $0.ansi[start + index] = $1 }
                            .labelsHidden()
                            .help(name)
                    }
                }
            }
        }
    }

    private func color(
        _ name: String, _ value: HexColor, _ set: @escaping (inout ThemePalette, HexColor) -> Void
    ) -> some View {
        ColorPicker(name, selection: Binding(
            get: { Color(value) },
            set: { picked in
                // Without a change, the colours made from this one stay as they are.
                let new = HexColor(NSColor(picked))
                if new != value { edit { set(&$0, new) } }
            }
        ), supportsOpacity: false)
    }

    private func edit(_ change: (inout ThemePalette) -> Void) {
        settings.update { $0.editTheme(theme.id, change) }
    }
}

extension Color {
    fileprivate init(_ hex: HexColor) { self.init(Theme.color(hex)) }
}

extension ThemePalette {
    fileprivate var shownName: String { name.isEmpty ? "Theme without a name" : name }
}
