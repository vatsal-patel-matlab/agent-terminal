import AppKit
import SwiftUI

/// The search field, the list and the line with the keys.
@MainActor
final class PaletteContentView: NSView, Themed {
    private static let headerHeight: CGFloat = 60
    private static let footerHeight: CGFloat = 40

    private let field: NSTextField
    private let icon = NSImageView(image: NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil) ?? NSImage())
    private let lines = [PaletteContentView.line(), PaletteContentView.line()]

    init(
        field: NSTextField, model: PaletteModel, onRun: @escaping (PaletteEntry) -> Void,
        onMode: @escaping (PaletteMode) -> Void, onShortcuts: @escaping () -> Void
    ) {
        self.field = field
        super.init(frame: .zero)
        Self.setUp(field)
        icon.symbolConfiguration = .init(pointSize: 17, weight: .medium)
        let mode = Self.hosting(PaletteModePicker(model: model, onPick: onMode))
        let list = Self.hosting(PaletteListView(model: model, onRun: onRun))
        let footer = Self.hosting(PaletteFooter(model: model, onShortcuts: onShortcuts))
        // Otherwise a long list would make the window grow.
        list.sizingOptions = []
        footer.sizingOptions = []
        for view in [icon, field, mode, lines[0], list, lines[1], footer] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20),
            icon.widthAnchor.constraint(equalToConstant: 22),
            icon.centerYAnchor.constraint(equalTo: topAnchor, constant: Self.headerHeight / 2),
            field.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
            field.trailingAnchor.constraint(equalTo: mode.leadingAnchor, constant: -12),
            field.centerYAnchor.constraint(equalTo: icon.centerYAnchor),
            mode.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            mode.centerYAnchor.constraint(equalTo: icon.centerYAnchor),
            lines[0].topAnchor.constraint(equalTo: topAnchor, constant: Self.headerHeight),
            list.topAnchor.constraint(equalTo: lines[0].bottomAnchor),
            list.bottomAnchor.constraint(equalTo: lines[1].topAnchor),
            lines[1].bottomAnchor.constraint(equalTo: footer.topAnchor),
            footer.bottomAnchor.constraint(equalTo: bottomAnchor),
            footer.heightAnchor.constraint(equalToConstant: Self.footerHeight),
        ])
        for view in [lines[0], list, lines[1], footer] {
            view.leadingAnchor.constraint(equalTo: leadingAnchor).isActive = true
            view.trailingAnchor.constraint(equalTo: trailingAnchor).isActive = true
        }
        applyTheme()
    }

    func applyTheme() {
        icon.contentTintColor = Theme.mutedText
        field.textColor = Theme.text
        lines.forEach { $0.layer?.backgroundColor = Theme.hairline.cgColor }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    private static func setUp(_ field: NSTextField) {
        field.font = .systemFont(ofSize: 18)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.cell?.isScrollable = true
        field.cell?.wraps = false
    }

    private static func hosting<Content: View>(_ view: Content) -> NSHostingView<Content> {
        NSHostingView(rootView: view)
    }

    private static func line() -> NSView {
        let line = NSView()
        line.wantsLayer = true
        line.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return line
    }
}
