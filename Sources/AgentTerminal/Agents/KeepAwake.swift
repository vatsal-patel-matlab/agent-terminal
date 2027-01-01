import AgentCore
import SwiftUI

/// Stops the Mac from going to sleep by itself while an agent works. The display may still turn off.
@MainActor
final class KeepAwake: ObservableObject {
    private static let isOnKey = "keepAwakeWhileWorking"

    /// On until the user turns it off.
    @Published var isOn: Bool {
        didSet {
            defaults.set(isOn, forKey: Self.isOnKey)
            refresh()
        }
    }
    private let defaults: UserDefaults
    private let store: AgentStore
    private var activity: NSObjectProtocol?

    init(store: AgentStore, defaults: UserDefaults) {
        self.store = store
        self.defaults = defaults
        isOn = defaults.object(forKey: Self.isOnKey) as? Bool ?? true
    }

    /// Call it after each status change. Quitting closes every pane, so it also lets go then.
    func refresh() {
        let isNeeded = isOn && AgentOverview(store.summaries).workingCount > 0
        if isNeeded, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: .idleSystemSleepDisabled, reason: "Agents are working")
            Log.app.info("keep awake on")
        } else if !isNeeded, let held = activity {
            ProcessInfo.processInfo.endActivity(held)
            activity = nil
            Log.app.info("keep awake off")
        }
    }
}

struct AgentsSection: View {
    @ObservedObject var keepAwake: KeepAwake

    var body: some View {
        Section("Agents") {
            Toggle(isOn: $keepAwake.isOn) {
                Text("Keep the Mac awake while agents work")
                Text("The screen can still turn off. When no agent works, the Mac sleeps as usual. Closing the lid still puts it to sleep.")
            }
        }
    }
}
