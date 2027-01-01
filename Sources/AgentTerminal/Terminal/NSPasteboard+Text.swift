import AppKit

extension NSPasteboard {
    func replace(with text: String) {
        clearContents()
        setString(text, forType: .string)
    }
}
