import AppKit
import SwiftUI

enum SettingsPage: String, CaseIterable, Identifiable {
    case general = "General"
    case appearance = "Appearance"
    case agents = "Agents"
    case browser = "Browser"
    case shortcuts = "Keyboard Shortcuts"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .appearance: return "paintpalette"
        case .agents: return "person.2"
        case .browser: return "globe"
        case .shortcuts: return "keyboard"
        }
    }
}

/// Which page is open, and the shortcuts of the menus at that moment.
@MainActor
final class SettingsNavigation: ObservableObject {
    @Published var page = SettingsPage.general
    @Published var shortcuts: [ShortcutItem] = []
}

/// The one settings window (⌘,). Its page with the shortcuts also opens with ⌘/.
@MainActor
final class SettingsWindow {
    private let settings: SettingsStore
    private let browser: BrowserSettings
    private let textSize: TextSizeSettings
    private let tabs: TabSettings
    private let keepAwake: KeepAwake
    private let shortcut: GlobalShortcut
    private let navigation = SettingsNavigation()
    private var window: NSWindow?

    init(
        settings: SettingsStore, browser: BrowserSettings, textSize: TextSizeSettings, tabs: TabSettings,
        keepAwake: KeepAwake, shortcut: GlobalShortcut
    ) {
        self.settings = settings
        self.browser = browser
        self.textSize = textSize
        self.tabs = tabs
        self.keepAwake = keepAwake
        self.shortcut = shortcut
    }

    /// Without a page it stays where the user was.
    func show(_ page: SettingsPage? = nil) {
        navigation.shortcuts = MenuCommands.shortcuts(in: NSApp.mainMenu) + (shortcut.isOn ? [ShortcutItem.global] : []) + ShortcutItem.others
        if let page { navigation.page = page }
        let window = window ?? makeWindow()
        self.window = window
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let view = SettingsView(
            navigation: navigation, settings: settings, browser: browser, textSize: textSize, tabs: tabs, keepAwake: keepAwake,
            shortcut: shortcut
        )
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = "Settings"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        ThemedWindows.add(window)
        window.center()
        return window
    }
}

struct SettingsView: View {
    private static let size = CGSize(width: 760, height: 540)
    private static let sidebarWidth: CGFloat = 220

    @ObservedObject var navigation: SettingsNavigation
    @ObservedObject var settings: SettingsStore
    @ObservedObject var browser: BrowserSettings
    let textSize: TextSizeSettings
    @ObservedObject var tabs: TabSettings
    let keepAwake: KeepAwake
    let shortcut: GlobalShortcut

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: Self.sidebarWidth)
            Divider()
            VStack(spacing: 0) {
                if let problem = settings.problem {
                    Label(problem, systemImage: "exclamationmark.triangle").font(.system(size: 12)).padding(10)
                }
                page.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color(nsColor: Theme.raised))
    }

    private var sidebar: some View {
        VStack(spacing: 4) {
            ForEach(SettingsPage.allCases) { page in
                let isOpen = page == navigation.page
                Button {
                    navigation.page = page
                } label: {
                    HStack(spacing: 10) {
                        CommandIcon(symbol: page.symbol, isSelected: isOpen)
                        Text(page.rawValue).font(.system(size: 13, weight: isOpen ? .medium : .regular))
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(Color(nsColor: Theme.text))
                    .padding(.horizontal, 8)
                    .frame(height: 38)
                    .background(Color(nsColor: isOpen ? Theme.selected : .clear), in: RoundedRectangle(cornerRadius: 9))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOpen ? .isSelected : [])
            }
            Spacer()
        }
        .padding(12)
    }

    @ViewBuilder private var page: some View {
        switch navigation.page {
        case .general: form { TextSizeSection(textSize: textSize); tabSection }
        case .appearance: AppearanceSettingsView(settings: settings)
        case .agents: form { AgentsSection(keepAwake: keepAwake); GlobalShortcutSection(shortcut: shortcut) }
        case .browser: form { browserSection }
        case .shortcuts: ShortcutsView(items: navigation.shortcuts, settings: settings)
        }
    }

    private func form<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        Form(content: content).formStyle(.grouped).scrollContentBackground(.hidden)
    }

    private var browserSection: some View {
        Section("Browser") {
            Toggle(isOn: $browser.isOn) {
                Text("Show a browser in the app")
                Text("Open it with the globe button or the Browser tab beside Changes. When this is off, use your own browser as before.")
            }
            Toggle(isOn: $browser.allowsClaude) {
                Text("Let Claude use it")
                Text("Claude can open and test pages in it. It can then also see and use every site where you are logged in there. Sessions that are already open learn about it after a restart.")
            }
            .disabled(!browser.isOn)
        }
    }

    private var tabSection: some View {
        Section("Tabs") {
            Toggle(isOn: $tabs.reopens) {
                Text("Open my tabs again when the app starts")
                Text("With their splits, names and folders. A tab where Claude was open offers to resume the conversation.")
            }
            Toggle(isOn: $tabs.resumesClaude) {
                Text("Resume Claude chats automatically")
                Text("When the app starts, Claude opens again in those tabs by itself. Nothing is sent to it. A tab where you type first is left alone.")
            }
            .disabled(!tabs.reopens)
        }
    }
}
