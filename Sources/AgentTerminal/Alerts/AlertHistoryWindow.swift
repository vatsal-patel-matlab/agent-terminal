import AgentCore
import AppKit
import SwiftUI

/// The alerts of this run, in memory only.
@MainActor
final class AlertHistoryStore: ObservableObject {
    @Published var history = AlertHistory()
}

/// Lists every alert. The search field keeps the keyboard, so you can type, choose with the arrows and press Return.
@MainActor
final class AlertHistoryWindow: NSObject, NSWindowDelegate {
    private static let returnKey: UInt16 = 36
    private static let escapeKey: UInt16 = 53
    private static let upKey: UInt16 = 126
    private static let downKey: UInt16 = 125

    private let model: AlertHistoryModel
    private let isOpen: (PaneID) -> Bool
    private let onOpen: (PaneID) -> Void
    private var window: NSWindow?
    private var keyMonitor: Any?

    init(store: AlertHistoryStore, isOpen: @escaping (PaneID) -> Bool, onOpen: @escaping (PaneID) -> Void) {
        model = AlertHistoryModel(store: store)
        self.isOpen = isOpen
        self.onOpen = onOpen
        super.init()
    }

    func toggle() {
        if window?.isVisible == true {
            close()
        } else {
            show()
        }
    }

    private func show() {
        let window = window ?? makeWindow()
        self.window = window
        model.opened()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        keyMonitor = keyMonitor ?? NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.window else { return event }
            return handle(event) ? nil : event
        }
    }

    private func close() {
        window?.orderOut(nil)
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    func windowWillClose(_ notification: Notification) {
        close()
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 520),
            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false
        )
        window.title = AppAction.history.title
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.minSize = NSSize(width: 420, height: 300)
        window.contentView = NSHostingView(rootView: AlertHistoryView(model: model, open: { [weak self] in self?.openChosen() }))
        ThemedWindows.add(window)
        window.center()
        return window
    }

    private func handle(_ event: NSEvent) -> Bool {
        // While a word is being composed, as in Japanese, these keys belong to it.
        if (event.window?.firstResponder as? NSTextInputClient)?.hasMarkedText() == true { return false }
        guard event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift]) else { return false }
        switch event.keyCode {
        case Self.escapeKey: close()
        case Self.returnKey: openChosen()
        case Self.upKey: model.move(by: -1)
        case Self.downKey: model.move(by: 1)
        default: return false
        }
        return true
    }

    private func openChosen() {
        guard let entry = model.chosenEntry else { return }
        guard isOpen(entry.pane) else {
            model.notice = "The tab of this alert is closed."
            return
        }
        onOpen(entry.pane)
    }
}

@MainActor
final class AlertHistoryModel: ObservableObject {
    let store: AlertHistoryStore
    @Published var search = "" { didSet { if search != oldValue { chosen = nil; notice = nil } } }
    @Published var chosen: UUID? { didSet { if chosen != oldValue { notice = nil } } }
    @Published var notice: String?
    /// Counts up each time the window opens, so the search field gets the keyboard.
    @Published var timesShown = 0

    init(store: AlertHistoryStore) {
        self.store = store
    }

    var entries: [AlertHistory.Entry] { store.history.matching(search) }

    /// Without a choice it is the newest one, so Return works right after typing.
    var chosenEntry: AlertHistory.Entry? {
        let entries = entries
        return entries.first { $0.id == chosen } ?? entries.first
    }

    func opened() {
        search = ""
        chosen = nil
        notice = nil
        timesShown += 1
    }

    func move(by offset: Int) {
        let entries = entries
        guard !entries.isEmpty else { return }
        let index = entries.firstIndex { $0.id == chosen } ?? 0
        chosen = entries[min(entries.count - 1, max(0, index + offset))].id
    }

    func clear() {
        store.history.clear()
        opened()
    }
}
