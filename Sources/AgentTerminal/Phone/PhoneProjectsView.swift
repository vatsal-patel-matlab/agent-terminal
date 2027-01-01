import AgentCore
import AppKit
import SwiftUI

/// The projects a phone may use, and a phone session started from the Mac.
struct PhoneProjectsView: View {
    @ObservedObject var sessions: PhoneSessions
    @State private var problem: String?
    @State private var chosen = ""
    @State private var task = ""
    @State private var isStarting = false
    @State private var startNote: String?
    @State private var startProblem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            projects
            Hairline()
            newSession
        }
    }

    private var projects: some View {
        PhoneSection(title: "Allowed projects") {
            if sessions.projects.isEmpty {
                PhoneNote(text: "A phone can start work only in the projects you add here.")
            }
            ForEach(sessions.projects, id: \.self) { path in
                HStack(spacing: 10) {
                    Image(systemName: "folder").accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name(path))
                        PhoneNote(text: path)
                    }
                    Spacer(minLength: 12)
                    Button("Remove") { sessions.removeProject(path) }
                        .buttonStyle(DashboardButtonStyle(kind: .filled, isSmall: true))
                        .help("Phones can no longer start work here. The folder stays.")
                        .accessibilityLabel("Remove \(name(path)) from the allowed projects")
                }
            }
            PhoneNote(text: "New to Claude? Start Claude once in the project on this Mac and answer its trust question. A phone cannot answer it.")
            Button("Add Project…", action: addProject)
                .buttonStyle(DashboardButtonStyle(kind: .filled))
            if let problem { PhoneProblemText(text: problem) }
        }
    }

    private var newSession: some View {
        PhoneSection(title: "New phone session") {
            PhoneNote(text: "Starts Claude in its own worktree with the phone limits. You can go on with it from your phone.")
            Picker("Project", selection: Binding(get: { project ?? "" }, set: { chosen = $0 })) {
                if sessions.projects.isEmpty { Text("Add a project first").tag("") }
                ForEach(sessions.projects, id: \.self) { Text(name($0)).tag($0) }
            }
            .disabled(sessions.projects.isEmpty)
            TextField("What should Claude do?", text: $task, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(3...8)
                .accessibilityLabel("What should Claude do?")
            HStack(spacing: 10) {
                Button("Start Session", action: start)
                    .buttonStyle(DashboardButtonStyle(kind: .accent))
                    .disabled(!canStart)
                if isStarting { PhoneNote(text: "Starting…") }
                if let startNote { PhoneNote(text: startNote) }
            }
            if let startProblem { PhoneProblemText(text: startProblem) }
        }
    }

    /// The chosen one can have been removed from the list.
    private var project: String? {
        sessions.projects.contains(chosen) ? chosen : sessions.projects.first
    }

    private var canStart: Bool {
        !isStarting && project != nil && !task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func name(_ path: String) -> String {
        ProjectName.shown(path, among: sessions.projects)
    }

    private func addProject() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Add"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { problem = await sessions.addProject(url.resolvingSymlinksInPath().path) }
    }

    private func start() {
        guard canStart, let project else { return }
        let sent = task
        isStarting = true
        startNote = nil
        startProblem = nil
        Task {
            switch await sessions.start(project: project, task: sent) {
            case .success:
                startNote = "Started in a new tab."
                // Keep what was typed in the meantime.
                if task == sent { task = "" }
            case .failure(let reason):
                startProblem = reason.text
            }
            isStarting = false
        }
    }
}
