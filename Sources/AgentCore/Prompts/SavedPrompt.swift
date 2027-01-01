/// A prompt that the user saved to send again.
public struct SavedPrompt: SavedItem, Equatable {
    public static let fileName = "prompts.json"

    public var name: String
    public var text: String

    public init(name: String, text: String) {
        self.name = name
        self.text = text
    }
}
