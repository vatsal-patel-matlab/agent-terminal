import AgentCore
import Carbon.HIToolbox
import SwiftUI

/// ⌃⌥⌘A from any app. Carbon's hot keys need no Accessibility permission. On until the user turns it off.
@MainActor
final class GlobalShortcut: ObservableObject {
    static let title = "Jump to the waiting agent from any app"
    static let keys = "⌃⌥⌘A"
    private static let key = "globalShortcut"
    private static let signature: OSType = 0x4147_544D // "AGTM"

    @Published var isOn: Bool {
        didSet {
            defaults.set(isOn, forKey: Self.key)
            update()
        }
    }
    @Published private(set) var failed = false
    private let defaults: UserDefaults
    private let onPress: () -> Void
    private var handler: EventHandlerRef?
    private var hotKey: EventHotKeyRef?

    init(defaults: UserDefaults, onPress: @escaping () -> Void) {
        self.defaults = defaults
        self.onPress = onPress
        isOn = defaults.object(forKey: Self.key) as? Bool ?? true
    }

    /// Registers the keys, or gives them back.
    func update() {
        stop()
        guard isOn else { return }
        let status = register()
        failed = status != noErr
        if failed {
            Log.settings.error("global shortcut failed status=\(status, privacy: .public)")
            stop()
        }
    }

    /// Carbon keeps a plain pointer to this object, so this must run before the object goes away.
    func stop() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
        hotKey = nil
        handler = nil
    }

    private func register() -> OSStatus {
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            let shortcut = Unmanaged<GlobalShortcut>.fromOpaque(context).takeUnretainedValue()
            // A later turn of the main actor, so that no window work runs inside Carbon's callback.
            Task { @MainActor in shortcut.onPress() }
            return noErr
        }, 1, &pressed, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard status == noErr else { return status }
        return RegisterEventHotKey(
            UInt32(kVK_ANSI_A), UInt32(controlKey | optionKey | cmdKey),
            EventHotKeyID(signature: Self.signature, id: 1), GetApplicationEventTarget(), 0, &hotKey
        )
    }
}

/// The part of the settings window for the shortcut.
struct GlobalShortcutSection: View {
    @ObservedObject var shortcut: GlobalShortcut

    var body: some View {
        Section("Global Shortcut") {
            Toggle(isOn: $shortcut.isOn) {
                Text("\(GlobalShortcut.title) (\(GlobalShortcut.keys))")
                Text("When no agent needs you, it only brings Agent Terminal to the front.")
            }
            if shortcut.isOn, shortcut.failed {
                Label("macOS did not accept this shortcut. Another app may use it.", systemImage: "exclamationmark.triangle")
            }
        }
    }
}
