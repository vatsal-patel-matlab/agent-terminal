import AppKit
import SwiftUI

/// The one settings window (⌘,).
@MainActor
final class SettingsWindow {
    private let browser: BrowserSettings
    private let textSize: TextSizeSettings
    private let tabs: TabSettings
    private var window: NSWindow?

    init(browser: BrowserSettings, textSize: TextSizeSettings, tabs: TabSettings) {
        self.browser = browser
        self.textSize = textSize
        self.tabs = tabs
    }

    func show() {
        let window = window ?? makeWindow()
        self.window = window
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let view = SettingsView(browser: browser, textSize: textSize, tabs: tabs)
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = "Settings"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.center()
        return window
    }
}

struct SettingsView: View {
    @ObservedObject var browser: BrowserSettings
    let textSize: TextSizeSettings
    @ObservedObject var tabs: TabSettings

    var body: some View {
        Form {
            TextSizeSection(textSize: textSize)
            Section("Browser") {
                Toggle(isOn: $browser.isOn) {
                    Text("Show a browser in the app")
                    Text("Open it with the globe button, ⇧⌘B, or the Browser tab beside Changes. When this is off, use your own browser as before.")
                }
                Toggle(isOn: $browser.allowsClaude) {
                    Text("Let Claude use it")
                    Text("Claude can open and test pages in it. It can then also see and use every site where you are logged in there. Sessions that are already open learn about it after a restart.")
                }
                .disabled(!browser.isOn)
            }
            Section("Tabs") {
                Toggle(isOn: $tabs.reopens) {
                    Text("Open my tabs again when the app starts")
                    Text("With their splits, names and folders. Claude does not start by itself: a tab where it was open offers to resume the conversation.")
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
    }
}
