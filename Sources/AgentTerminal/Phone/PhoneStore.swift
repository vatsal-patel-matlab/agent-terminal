import AgentCore
import Darwin
import Foundation

/// The file with the paired phones. It holds only the hash of each key.
struct PhoneStore {
    var url: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("AgentTerminal", isDirectory: true)
        .appendingPathComponent("phones.json")

    /// A file that cannot be read means that nobody is paired.
    func load() -> PairedPhones {
        guard FileManager.default.fileExists(atPath: url.path) else { return PairedPhones() }
        do {
            return try JSONDecoder().decode(PairedPhones.self, from: Data(contentsOf: url))
        } catch {
            Log.phone.error("paired phones could not be read")
            return PairedPhones()
        }
    }

    /// Writes a private file first and then swaps it in, so it is never half written or readable by others.
    func save(_ phones: PairedPhones) -> Bool {
        let files = FileManager.default
        let folder = url.deletingLastPathComponent()
        let draft = folder.appendingPathComponent(".phones-\(UUID().uuidString).json")
        do {
            try files.createDirectory(
                at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
            let data = try JSONEncoder().encode(phones)
            guard files.createFile(atPath: draft.path, contents: data, attributes: [.posixPermissions: 0o600]),
                  rename(draft.path, url.path) == 0
            else {
                try? files.removeItem(at: draft)
                Log.phone.error("paired phones could not be saved")
                return false
            }
            return true
        } catch {
            Log.phone.error("paired phones could not be saved")
            return false
        }
    }
}
