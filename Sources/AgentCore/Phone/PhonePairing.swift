import Foundation

/// Pairs one phone at a time: show a code, wait for the click on the Mac, hand out the key once.
public struct PhonePairing: Sendable {
    public struct Waiting: Equatable, Sendable {
        public var login: String
        /// Six digits, shown on both screens.
        public var number: String
        public var name: String

        public init(login: String, number: String, name: String) {
            self.login = login
            self.number = number
            self.name = name
        }
    }

    public enum StatusAnswer: Equatable, Sendable {
        case waiting
        case refused
        case paired(key: String, login: String, name: String)
    }

    private enum State: Sendable {
        case idle
        case showing(code: String, time: DateInterval, wrong: Int)
        case asking(Waiting, ticket: String, time: DateInterval)
        case approved(Waiting, ticket: String, time: DateInterval)
    }

    private var state = State.idle

    public init() {}

    /// The phone that waits for the click on the Mac.
    public var waiting: Waiting? {
        guard case .asking(let waiting, _, _) = state else { return nil }
        return waiting
    }

    /// The new code, or nil when no random bytes could be made.
    public mutating func start(now: Date) -> String? {
        cancel()
        guard let code = PhoneSecret.random(bytes: 16) else { return nil }
        state = .showing(code: code, time: DateInterval(start: now, duration: PhoneLimits.codeSeconds), wrong: 0)
        return code
    }

    public func showsCode(at now: Date) -> Bool {
        guard case .showing(_, let time, _) = state else { return false }
        return time.contains(now)
    }

    public mutating func use(
        code: String, login: String, name: String, now: Date
    ) -> (number: String, ticket: String)? {
        guard case .showing(let right, let time, let wrong) = state else { return nil }
        guard time.contains(now) else {
            cancel()
            return nil
        }
        guard PhoneSecret.same(code, right) else {
            if wrong + 1 >= PhoneLimits.wrongCodes {
                cancel()
            } else {
                state = .showing(code: right, time: time, wrong: wrong + 1)
            }
            return nil
        }
        // The code is used up from here, also when the rest fails.
        cancel()
        guard !login.isEmpty, let ticket = PhoneSecret.random(bytes: 16) else { return nil }
        let number = String(format: "%06d", Int.random(in: 0...999_999))
        let waiting = Waiting(login: login, number: number, name: Self.cleanName(name))
        state = .asking(waiting, ticket: ticket, time: DateInterval(start: now, duration: PhoneLimits.confirmSeconds))
        return (number, ticket)
    }

    /// Only for the click on the Mac.
    public mutating func approve(now: Date) {
        guard case .asking(let waiting, let ticket, let time) = state else { return }
        guard time.contains(now) else {
            cancel()
            return
        }
        // New time, so a click in the last second still reaches the phone.
        let pickUp = DateInterval(start: now, duration: PhoneLimits.confirmSeconds)
        state = .approved(waiting, ticket: ticket, time: pickUp)
    }

    public mutating func status(ticket: String, login: String, now: Date) -> StatusAnswer {
        switch state {
        case .idle, .showing:
            return .refused
        case .asking(let waiting, let right, let time):
            guard time.contains(now) else {
                cancel()
                return .refused
            }
            return PhoneSecret.same(ticket, right) && waiting.login == login ? .waiting : .refused
        case .approved(let waiting, let right, let time):
            guard time.contains(now) else {
                cancel()
                return .refused
            }
            // Somebody else's question must not use up the answer for the real phone.
            guard PhoneSecret.same(ticket, right), waiting.login == login else { return .refused }
            cancel()
            guard let key = PhoneSecret.random(bytes: 32) else { return .refused }
            return .paired(key: key, login: waiting.login, name: waiting.name)
        }
    }

    public mutating func cancel() {
        state = .idle
    }

    /// The name comes from the phone and is shown beside the Pair button, so it must not be able to fake other text.
    private static func cleanName(_ name: String) -> String {
        let short = String(String.UnicodeScalarView(name.unicodeScalars.prefix(40)))
        let words = VisibleText.show(short).split(whereSeparator: \.isWhitespace)
        return words.isEmpty ? "Phone" : words.joined(separator: " ")
    }
}
