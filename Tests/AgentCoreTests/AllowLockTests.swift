import AgentCore
import Foundation
import Testing

@Test func allowLockEndsByItself() {
    let start = Date(timeIntervalSince1970: 1000)
    var lock = AllowLock()
    #expect(!lock.isLocked(at: start))
    lock.lock(at: start)
    #expect(lock.isLocked(at: start + AllowLock.seconds / 2))
    #expect(!lock.isLocked(at: start + AllowLock.seconds))
}
