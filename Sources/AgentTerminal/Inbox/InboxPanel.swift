import AgentCore
import AppKit
import SwiftUI

/// The inbox window. It reads held requests and never keeps a copy of them.
@MainActor
final class InboxPanel: NSObject, NSWindowDelegate {
    private let requests: RequestController
    private let store: AgentStore
    private let placeOf: (PaneID) -> String
    private let folderOf: (PaneID) -> String
    private let onOpen: (PaneID) -> Void
    private var panel: NSPanel?
    let model = InboxModel()
    private var keyMonitor: Any?
    private var tick: Timer?
    private var allowLock = AllowLock()

    init(
        requests: RequestController,
        store: AgentStore,
        placeOf: @escaping (PaneID) -> String,
        folderOf: @escaping (PaneID) -> String,
        onOpen: @escaping (PaneID) -> Void
    ) {
        self.requests = requests
        self.store = store
        self.placeOf = placeOf
        self.folderOf = folderOf
        self.onOpen = onOpen
        super.init()
        requests.onChange = { [weak self] in self?.reload() }
    }

    func toggle() {
        if panel?.isVisible == true {
            close()
        } else {
            show(selecting: nil)
        }
    }

    func show(selecting id: HeldRequest.ID?) {
        let panel = panel ?? makePanel()
        self.panel = panel
        if let id { model.selected = .held(id) }
        reload()
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        startTick()
        installKeys()
    }

    func close() {
        panel?.orderOut(nil)
        tick?.invalidate()
        tick = nil
        removeKeys()
    }

    func windowWillClose(_ notification: Notification) {
        close()
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 920, height: 560),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered, defer: false
        )
        panel.title = "Inbox"
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.backgroundColor = Theme.raised
        panel.titlebarAppearsTransparent = true
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.minSize = NSSize(width: 720, height: 420)
        panel.contentView = NSHostingView(rootView: InboxView(model: model, actions: actions()))
        panel.center()
        return panel
    }

    private func actions() -> InboxActions {
        InboxActions(
            select: { [weak self] row in self?.select(row) },
            allow: { [weak self] in self?.allow() },
            deny: { [weak self] in self?.beginDeny() },
            sendDeny: { [weak self] in self?.sendDeny() },
            sendAnswer: { [weak self] in self?.sendAnswer() },
            openTab: { [weak self] in self?.openTab() },
            cancelDeny: { [weak self] in self?.model.denying = false }
        )
    }

    private func reload() {
        model.held = requests.requests
        model.waiting = requests.waitingWithoutHold()
        model.placeOf = placeOf
        model.folderOf = folderOf
        model.statusOf = { [store] in store.status(of: $0) }
        model.now = Date()
        if let selected = model.selected, !model.rows.contains(selected) {
            model.selected = model.rows.first
        } else if model.selected == nil {
            model.selected = model.rows.first
        }
        model.objectWillChange.send()
    }

    private func startTick() {
        tick?.invalidate()
        tick = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.model.now = Date(); self?.reload() }
        }
    }

    private func installKeys() {
        removeKeys()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.panel else { return event }
            return self.handle(event) ? nil : event
        }
    }

    private func removeKeys() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    private func handle(_ event: NSEvent) -> Bool {
        // While the user writes, a held key and the arrows belong to the text.
        let isWriting = panel?.firstResponder is NSText
        if event.isARepeat { return !isWriting }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.keyCode == 53 {
            if model.denying {
                model.denying = false
                reload()
            } else {
                close()
            }
            return true
        }
        if event.keyCode == 36, flags.isEmpty {
            if model.denying { sendDeny() }
            return true
        }
        if flags == .command, event.keyCode == 36 {
            allow()
            return true
        }
        if flags == .command, event.keyCode == 51 {
            beginDeny()
            return true
        }
        if flags == .command, event.charactersIgnoringModifiers == "o" {
            openTab()
            return true
        }
        if isWriting { return false }
        if event.keyCode == 126 { move(-1); return true }
        if event.keyCode == 125 { move(1); return true }
        return false
    }

    func select(_ row: InboxRow) {
        model.selected = row
    }

    private func move(_ delta: Int) {
        let rows = model.rows
        guard !rows.isEmpty else { return }
        let index = model.selected.flatMap { rows.firstIndex(of: $0) } ?? 0
        model.selected = rows[(index + delta + rows.count) % rows.count]
        reload()
    }

    func allow() {
        // Command+Return while writing a reason must not allow the request.
        guard !model.denying, !allowLock.isLocked(at: Date()), let id = model.selectedHeld else { return }
        if case .question = requests.request(id)?.content {
            sendAnswer()
            return
        }
        finish(requests.answer(id, .allow))
    }

    func beginDeny() {
        guard model.selectedHeld != nil, case .tool = requests.request(model.selectedHeld!)?.content else { return }
        model.denying = true
        model.denyReason = ""
        reload()
    }

    private func sendDeny() {
        guard let id = model.selectedHeld else { return }
        finish(requests.answer(id, .deny(model.denyReason)))
    }

    private func sendAnswer() {
        guard let id = model.selectedHeld, let request = requests.request(id),
              case .question(let form) = request.content
        else { return }
        let choices = model.choices[id] ?? Array(repeating: QuestionForm.Choice(), count: form.questions.count)
        finish(requests.answer(id, .answer(choices)))
    }

    private func finish(_ result: RequestController.AnswerResult) {
        model.denying = false
        if result == .noLongerWaiting {
            model.notice = "No longer waiting"
        } else {
            allowLock.lock(at: Date())
            model.allowLocked = true
            DispatchQueue.main.asyncAfter(deadline: .now() + AllowLock.seconds + 0.05) { [weak self] in
                self?.model.allowLocked = false
                self?.reload()
            }
        }
        reload()
    }

    private func openTab() {
        guard let pane = model.selectedPane else { return }
        onOpen(pane)
    }
}

enum InboxRow: Hashable {
    case held(UUID)
    case openTab(PaneID)
}

@MainActor
final class InboxModel: ObservableObject {
    @Published var held: [HeldRequest] = []
    @Published var waiting: [PaneID] = []
    @Published var selected: InboxRow? {
        // A reason is only for the request that it was written about.
        didSet { if selected != oldValue { denying = false } }
    }
    @Published var denying = false
    @Published var denyReason = ""
    @Published var notice: String?
    @Published var allowLocked = false
    @Published var now = Date()
    @Published var choices: [UUID: [QuestionForm.Choice]] = [:]
    var placeOf: (PaneID) -> String = { _ in "" }
    var folderOf: (PaneID) -> String = { _ in "" }
    var statusOf: (PaneID) -> AgentStatus = { _ in .noAgent }

    var rows: [InboxRow] {
        held.map { .held($0.id) } + waiting.map { .openTab($0) }
    }

    var selectedHeld: UUID? {
        if case .held(let id) = selected { return id }
        return nil
    }

    var selectedPane: PaneID? {
        switch selected {
        case .held(let id): return held.first { $0.id == id }?.pane
        case .openTab(let pane): return pane
        case nil: return nil
        }
    }
}

struct InboxActions {
    var select: (InboxRow) -> Void
    var allow: () -> Void
    var deny: () -> Void
    var sendDeny: () -> Void
    var sendAnswer: () -> Void
    var openTab: () -> Void
    var cancelDeny: () -> Void
}
