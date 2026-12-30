import AgentCore
import AppKit

enum PaneKeyMapping {
    static func paneKey(from event: NSEvent) -> PaneKey? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command) {
            return nil
        }
        let shifted = flags.contains(.shift) || flags.contains(.control) || flags.contains(.option)
        switch event.keyCode {
        case 36, 76:
            return shifted ? .other : .submit
        case 53:
            return shifted ? .other : .escape
        default:
            break
        }
        if let characters = event.characters, characters.count == 1, ("1"..."9").contains(characters) {
            return .digit
        }
        return .other
    }
}
