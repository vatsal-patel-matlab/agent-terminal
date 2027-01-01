import Testing
@testable import AgentCore

@Test func presetsOpenEmptyTerminalsInOneFolder() throws {
    let counts: [LayoutPreset: Int] = [.columns2: 2, .columns3: 3, .rows2: 2, .grid: 4, .large: 3]
    for preset in LayoutPreset.allCases {
        let (group, panes) = try #require(preset.tree(folder: "/shop").opened())
        #expect(panes.count == counts[preset])
        #expect(group.paneIDs() == panes.map(\.id))
        #expect(panes.allSatisfy { $0.saved.folder == "/shop" && $0.saved.startCommand == nil })
    }
}
