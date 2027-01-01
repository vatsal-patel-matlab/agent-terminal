import AgentCore
import AppKit

/// The item at the top of the screen: how many agents need you, and a list of all of them.
@MainActor
final class MenuBarItem: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let store: AgentStore
    private let placeOf: (PaneID) -> String
    private let onOpen: (PaneID?) -> Void
    private let onInbox: () -> Void
    private var shown: [AgentOverview.Counter]?
    private var phoneIsOn = false

    init(
        store: AgentStore, placeOf: @escaping (PaneID) -> String, onOpen: @escaping (PaneID?) -> Void,
        onInbox: @escaping () -> Void
    ) {
        self.store = store
        self.placeOf = placeOf
        self.onOpen = onOpen
        self.onInbox = onInbox
        super.init()
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        refresh()
    }

    /// Phone access must never be on without a sign of it.
    func showPhone(_ isOn: Bool) {
        guard isOn != phoneIsOn else { return }
        phoneIsOn = isOn
        shown = nil
        refresh()
    }

    func refresh() {
        let counters = AgentOverview(store.summaries).counters
        guard counters != shown else { return }
        shown = counters
        let spoken = counters.isEmpty ? "nothing active" : counters.map(\.spokenText).joined(separator: ", ")
        let phone = phoneIsOn ? ", phone access is on" : ""
        item.button?.title = phoneIsOn ? " Phone on" : ""
        item.button?.imagePosition = .imageLeading
        item.button?.image = MenuBarImage.make(counters)
        item.button?.toolTip = "Agent Terminal: \(spoken)\(phone)"
        item.button?.setAccessibilityLabel("Agent Terminal, \(spoken)\(phone)")
    }

    @objc private func openAgent(_ sender: NSMenuItem) {
        onOpen(sender.representedObject as? PaneID)
    }

    @objc private func openInbox(_ sender: Any?) {
        onInbox()
    }
}

extension MenuBarItem: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let rows = AgentOverview(store.summaries).rows
        if rows.isEmpty {
            menu.addItem(NSMenuItem(title: "No agents running", action: nil, keyEquivalent: ""))
        }
        for row in rows {
            let entry = makeItem(placeOf(row.pane))
            entry.representedObject = row.pane
            entry.image = StatusMark(row.status)?.image(size: StatusIconView.size)
            entry.attributedTitle = title(place: placeOf(row.pane), status: row.status.displayText ?? "")
            menu.addItem(entry)
        }
        menu.addItem(.separator())
        let inbox = NSMenuItem(title: "Open Inbox", action: #selector(openInbox(_:)), keyEquivalent: "")
        inbox.target = self
        menu.addItem(inbox)
        menu.addItem(makeItem("Open Agent Terminal"))
    }

    private func makeItem(_ title: String) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: #selector(openAgent(_:)), keyEquivalent: "")
        entry.target = self
        return entry
    }

    private func title(place: String, status: String) -> NSAttributedString {
        let text = NSMutableAttributedString(string: place, attributes: [.font: NSFont.menuFont(ofSize: 0)])
        text.append(NSAttributedString(string: "\n\(status)", attributes: [
            .font: NSFont.menuFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor,
        ]))
        return text
    }
}

/// One-colour picture, so macOS can match it to a light or dark menu bar.
enum MenuBarImage {
    private static let height: CGFloat = 18
    private static let markSize: CGFloat = 14

    static func make(_ counters: [AgentOverview.Counter]) -> NSImage {
        let marks = counters.compactMap { counter in
            StatusMark(counter.status).map { ($0, number(counter.count)) }
        }
        let width = marks.isEmpty ? height : marks.reduce(-8) { $0 + markSize + 3 + $1.1.size().width + 8 }
        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            if marks.isEmpty {
                StatusMark.appMark.draw(in: NSRect(x: 1, y: 1, width: 16, height: 16), color: .black)
            }
            var x: CGFloat = 0
            for (mark, number) in marks {
                mark.draw(in: NSRect(x: x, y: (height - markSize) / 2, width: markSize, height: markSize), color: .black)
                number.draw(at: NSPoint(x: x + markSize + 3, y: (height - number.size().height) / 2))
                x += markSize + 3 + number.size().width + 8
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func number(_ count: Int) -> NSAttributedString {
        NSAttributedString(string: "\(count)", attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.black,
        ])
    }
}
