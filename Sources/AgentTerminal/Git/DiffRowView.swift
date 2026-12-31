import AgentCore
import AppKit

struct DiffCommentDraft {
    var path: String
    var startLine: Int
    var endLine: Int
    var side: ReviewComment.Side
    var code: String

    /// Old and new lines together are about the new text, because that is what Claude can still find.
    init?(path: String, lines: [DiffLine]) {
        let new = lines.filter { $0.kind != .removed }
        side = new.isEmpty ? .old : .new
        let used = new.isEmpty ? lines : new
        let numbers = used.compactMap { new.isEmpty ? $0.oldNumber : $0.newNumber }
        guard let first = numbers.first, let last = numbers.last else { return nil }
        self.path = path
        startLine = first
        endLine = last
        code = used.map(\.text).joined(separator: "\n")
    }
}

/// Where the user is in the diff, so a reload can go back there.
struct DiffPlace {
    var path: String
    var offset: Int
}

enum DiffRow {
    case file(Int)
    case binary(Int)
    case hunk(Int, Int)
    case line(Int, Int, Int)
    case tooLarge
}

@MainActor
final class DiffKeyTable: NSTableView {
    var onKey: ((NSEvent) -> Bool)?

    override func keyDown(with event: NSEvent) {
        if onKey?(event) == true { return }
        super.keyDown(with: event)
    }
}

@MainActor
final class DiffRowView: NSTableCellView {
    private let label = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        label.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        label.lineBreakMode = .byTruncatingTail
        label.allowsExpansionToolTips = true
        addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        label.frame = bounds.insetBy(dx: 8, dy: 1)
    }

    func show(_ row: DiffRow, files: [DiffFile], folded: Set<String>, notes: [String: String], tooLarge: Bool) {
        switch row {
        case .file(let index):
            guard files.indices.contains(index) else { return }
            showFile(
                files[index], folded: folded.contains(files[index].path), note: notes[files[index].path], counts: !tooLarge
            )
        case .binary(let index):
            guard files.indices.contains(index) else { return }
            let size = files[index].byteSize.map { "\($0) bytes" } ?? "size unknown"
            label.stringValue = "    \(VisibleText.show(files[index].path))  \(size)"
            label.textColor = Theme.mutedText
            setAccessibilityLabel("Binary \(files[index].path), \(size)")
        case .hunk(let file, let hunk):
            guard files.indices.contains(file), files[file].hunks.indices.contains(hunk) else { return }
            label.stringValue = VisibleText.show(files[file].hunks[hunk].header)
            label.textColor = Theme.mutedText
            setAccessibilityLabel(label.stringValue)
        case .line(let file, let hunk, let line):
            guard files.indices.contains(file), files[file].hunks.indices.contains(hunk),
                  files[file].hunks[hunk].lines.indices.contains(line)
            else { return }
            showLine(files[file].hunks[hunk].lines[line])
        case .tooLarge:
            label.stringValue = tooLarge ? "Too large to show" : ""
            label.textColor = Theme.statusPermission
            setAccessibilityLabel("Too large to show")
        }
    }

    private func showFile(_ file: DiffFile, folded: Bool, note: String?, counts: Bool) {
        let mark = folded ? "▸" : "▾"
        let letter = Self.letter(file.change)
        let sign = Self.sign(file.change)
        var text = "\(mark) \(letter)  \(sign) \(VisibleText.show(file.path))"
        if file.change == .renamed, let old = file.oldPath {
            text += "  ← \(VisibleText.show(old))"
        }
        if counts { text += "   +\(file.added) −\(file.removed)" }
        if let note { text += "   \(note)" }
        label.stringValue = text
        label.textColor = Theme.text
        setAccessibilityLabel(
            "\(Self.word(file.change)) \(file.path), \(file.added) added, \(file.removed) removed"
                + (note.map { ", \($0)" } ?? "") + (folded ? ", folded" : "")
        )
    }

    private func showLine(_ line: DiffLine) {
        let old = line.oldNumber.map(String.init) ?? ""
        let new = line.newNumber.map(String.init) ?? ""
        let sign: String
        let word: String
        switch line.kind {
        case .added: sign = "+"; word = "added"; label.textColor = Theme.statusDone
        case .removed: sign = "−"; word = "removed"; label.textColor = Theme.mutedText
        case .context: sign = " "; word = "context"; label.textColor = Theme.text
        }
        label.stringValue = "\(old.padding(toLength: 5, withPad: " ", startingAt: 0)) \(new.padding(toLength: 5, withPad: " ", startingAt: 0)) \(sign) \(line.text)"
        setAccessibilityLabel("\(word) \(line.text)")
    }

    private static func letter(_ change: DiffFile.Change) -> String {
        switch change {
        case .added: return "A"
        case .modified: return "M"
        case .deleted: return "D"
        case .renamed: return "R"
        }
    }

    private static func sign(_ change: DiffFile.Change) -> String {
        switch change {
        case .added: return "+"
        case .modified: return "±"
        case .deleted: return "−"
        case .renamed: return "→"
        }
    }

    private static func word(_ change: DiffFile.Change) -> String {
        switch change {
        case .added: return "Added"
        case .modified: return "Modified"
        case .deleted: return "Deleted"
        case .renamed: return "Renamed"
        }
    }
}
