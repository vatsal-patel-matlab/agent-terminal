import Foundation
import Testing
@testable import AgentCore

@Test func elapsedTimeUsesTheLargestWholeUnit() {
    #expect(ElapsedText.short(0) == "0s")
    #expect(ElapsedText.short(59.9) == "59s")
    #expect(ElapsedText.short(60) == "1m")
    #expect(ElapsedText.short(3599) == "59m")
    #expect(ElapsedText.short(125 * 60) == "2h")
}

@Test func elapsedTimeSurvivesBrokenInput() {
    #expect(ElapsedText.short(-5) == "0s")
    #expect(ElapsedText.short(.nan) == "0s")
    #expect(ElapsedText.short(.infinity) == "0s")
}
