import AppKit
import SwiftUI

/// Shows one SwiftUI form as a sheet on a window.
@MainActor
final class FormSheet {
    private var sheet: NSWindow?

    /// Does nothing while another sheet is open, so its text is not lost.
    func present(_ form: some View, on window: NSWindow) {
        guard window.attachedSheet == nil else { return }
        let sheet = NSWindow(contentViewController: NSHostingController(rootView: form))
        sheet.styleMask = [.titled]
        sheet.appearance = window.appearance
        self.sheet = sheet
        window.beginSheet(sheet)
    }

    func close() {
        guard let sheet else { return }
        sheet.sheetParent?.endSheet(sheet)
        self.sheet = nil
    }
}
