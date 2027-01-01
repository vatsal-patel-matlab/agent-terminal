import AppKit

/// Offers each key to the lists before the focused view gets it. Menu and button shortcuts come earlier, so they win.
/// Only macOS 13 has lists that ask for this.
final class MainWindow: NSWindow {
    private let listKeys = NSHashTable<ListKeyView>.weakObjects()

    func addListKeys(_ view: ListKeyView) {
        listKeys.add(view)
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, listKeys.allObjects.contains(where: { $0.window === self && $0.handle(event) }) { return }
        super.sendEvent(event)
    }
}
