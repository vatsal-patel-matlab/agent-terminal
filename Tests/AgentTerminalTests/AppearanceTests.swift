import AgentCore
import AppKit
import SwiftTerm
import SwiftUI
import Testing
@testable import AgentTerminal

/// One after the other, because the theme is shared by the whole app.
@MainActor
@Suite(.serialized)
struct AppearanceTests {
    private func makeWorkspace(_ pane: PaneID) throws -> WorkspaceController {
        let workspace = try PracticeHome.workspace()
        let session = TerminalPaneSession(paneID: pane, startDirectory: "/tmp", socketPath: nil)
        session.terminalView.setFrameSize(NSSize(width: 600, height: 400))
        workspace.sessions[pane] = session
        workspace.model.addTab(pane)
        workspace.applyAppearance()
        return workspace
    }

    private func useTextSizes(in workspace: WorkspaceController) throws -> TextSizeSettings {
        let textSize = TextSizeSettings(defaults: try PracticeHome().defaults)
        workspace.attachTextSize(textSize)
        return textSize
    }

    @Test func everythingChangesWhileTheProgramKeepsItsStateAndText() throws {
        defer { Theme.palette = .dark; Theme.opacity = 1; PaneChromeView.inset = 8 }
        let pane = PaneID()
        let workspace = try makeWorkspace(pane)
        let view = try #require(workspace.sessions[pane]?.terminalView)
        // A full-screen program: bracketed paste, arrow keys of its own, no cursor, and its own cursor shape.
        view.feed(text: "hello\u{1b}[?2004h\u{1b}[?1h\u{1b}[?25l\u{1b}[5 q")
        let columns = view.getTerminal().cols
        workspace.settings.update {
            $0.theme = "paper"
            $0.lineSpacing = 1.5
            $0.opacity = 0.5
            $0.padding = 20
        }
        let textSize = try useTextSizes(in: workspace)
        textSize.set(20)
        #expect(view.font.pointSize == 20)
        #expect(view.lineSpacing == 1.5)
        #expect(HexColor(view.nativeBackgroundColor) == ThemePalette.paper.terminal)
        #expect(view.getTerminal().cols < columns)
        #expect(view.getTerminal().bracketedPasteMode)
        #expect(view.getTerminal().applicationCursor)
        #expect(view.caretFrame.width > 0)
        #expect(String(decoding: view.getTerminal().getBufferAsData(), as: UTF8.self).contains("hello"))
        #expect(view.getTerminal().options.cursorStyle == .blinkBar)
        #expect(PaneChromeView.inset == 20)
        workspace.settings.update { $0.cursorShape = .underline }
        #expect(view.getTerminal().options.cursorStyle == .steadyUnderline)
    }

    @Test func textSizeOfOnePaneKeepsItsDifference() throws {
        let (pane, other) = (PaneID(), PaneID())
        let workspace = try makeWorkspace(other)
        workspace.sessions[pane] = TerminalPaneSession(paneID: pane, startDirectory: "/tmp", socketPath: nil)
        workspace.model.addTab(pane)
        workspace.applyAppearance()
        workspace.changeTextSize(by: 3)
        #expect(workspace.sessions[pane]?.terminalView.font.pointSize == 16)
        #expect(workspace.sessions[other]?.terminalView.font.pointSize == 13)
        try useTextSizes(in: workspace).set(15)
        #expect(workspace.sessions[pane]?.terminalView.font.pointSize == 18)
        workspace.resetTextSize()
        #expect(workspace.sessions[pane]?.terminalView.font.pointSize == 15)
        // On the Agents page without a cursor in a terminal, no pane is meant.
        workspace.dashboardVisible = true
        workspace.changeTextSize(by: 3)
        #expect(workspace.sessions[pane]?.terminalView.font.pointSize == 15)
    }

    @Test func viewsFollowTheThemeInPlace() throws {
        defer { Theme.palette = .dark }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 40, height: 40), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 40, height: 40))
        let hosting = NSHostingView(rootView: SwiftUI.Color(Theme.window).overlay { Swatch() })
        hosting.frame = content.bounds
        let chrome = PaneChromeView(paneID: PaneID(), isSplit: true)
        content.addSubview(hosting)
        content.addSubview(chrome)
        window.contentView = content
        ThemedWindows.add(window)
        #expect(window.appearance?.name == .darkAqua)
        #expect(try shows(.dark, in: hosting))
        // Both are dark, so only the theme itself can make SwiftUI draw again.
        for theme in [ThemePalette.midnight, .paper] {
            Theme.palette = theme
            ThemedWindows.themeChanged()
            // Not `await`: another test could change the shared theme meanwhile.
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            #expect(try shows(theme, in: hosting))
            #expect(chrome.layer?.backgroundColor == Theme.terminal.cgColor)
        }
        #expect(window.appearance?.name == .aqua)
    }

    @Test func onlyASeeThroughWindowIsNotSolid() throws {
        defer { Theme.palette = .dark; Theme.opacity = 1 }
        let window = MainWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 500), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        ThemedWindows.add(window)
        let workspace = try PracticeHome.workspace()
        workspace.attach(to: window)
        #expect(window.isOpaque)
        workspace.settings.update { $0.opacity = 0.5 }
        // On a Mac that reduces transparency, it stays solid.
        let staysSolid = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        #expect(window.isOpaque == staysSolid)
        #expect((window.backgroundColor == .clear) == !staysSolid)
        workspace.settings.update { $0.opacity = 1 }
        #expect(window.isOpaque)
        #expect(window.backgroundColor == Theme.window)
    }

    /// Reads the theme only in its own body, like a view deep inside a page.
    private struct Swatch: View {
        var body: some View { SwiftUI.Color(Theme.raised) }
    }

    /// Compared with the same colour drawn the same way, because each screen changes colours a little.
    private func shows(_ theme: ThemePalette, in view: NSView) throws -> Bool {
        let references = try ThemePalette.builtIn.map { palette in
            let reference = NSHostingView(rootView: SwiftUI.Color(Theme.color(palette.raised)))
            reference.frame = view.bounds
            view.superview?.addSubview(reference)
            defer { reference.removeFromSuperview() }
            return (palette.id, try middleColor(of: reference))
        }
        // Views that are not drawn at all would look the same too.
        try #require(Set(references.map(\.1)).count > 1, "\(references)")
        let seen = try middleColor(of: view)
        let isShown = references.contains { $0.0 == theme.id && $0.1 == seen }
        if !isShown { Issue.record("\(theme.id) not shown, seen=\(seen.text) references=\(references.map { "\($0.0) \($0.1.text)" })") }
        return isShown
    }

    private func middleColor(of view: NSView) throws -> HexColor {
        view.layoutSubtreeIfNeeded()
        let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        return HexColor(try #require(image.colorAt(x: image.pixelsWide / 2, y: image.pixelsHigh / 2)))
    }

    @Test func brokenAndMissingImagesAreNoImage() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let broken = folder.appendingPathComponent("broken.png"), good = folder.appendingPathComponent("good.png")
        try Data("no image".utf8).write(to: broken)
        let pixels = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 4, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        try #require(pixels.representation(using: .png, properties: [:])).write(to: good)
        #expect(await AppearanceController.readImage(broken.path) == nil)
        #expect(await AppearanceController.readImage(folder.path) == nil)
        #expect(await AppearanceController.readImage("/nowhere/x.png") == nil)
        #expect(await AppearanceController.readImage(good.path)?.width == 8)
    }

    @Test func onlyFixedWidthFontsAreUsed() async {
        let choices = await TerminalFont.choices()
        #expect(choices.contains(.init(id: "Menlo-Regular", family: "Menlo")))
        #expect(!choices.contains { $0.family == "Helvetica" })
        #expect(TerminalFont.named("Menlo-Regular", size: 14).fontName == "Menlo-Regular")
        let system = NSFont.monospacedSystemFont(ofSize: 14, weight: .regular)
        for name in [nil, "No Such Font", "Helvetica"] { #expect(TerminalFont.named(name, size: 14) == system) }
    }
}
