import Foundation
import Testing
@testable import AgentCore

private let host = "my-mac.tail1234.ts.net"
private let login = "me@example.com"
private let start = Date(timeIntervalSince1970: 1_000_000)

private func paired(_ key: String = "secret") -> PairedPhones {
    var phones = PairedPhones()
    phones.add(login: login, name: "Phone", keyHash: PhoneSecret.hash(key), now: start)
    return phones
}

private func request(_ method: String = "POST", _ path: String = "/api/start") -> PhoneRequest {
    PhoneRequest(method: method, path: path, headers: [
        "host": host, "origin": "https://\(host)", PhoneGate.loginHeader: login, "cookie": "\(PhoneGate.cookieName)=secret",
    ])
}

private func pass(_ request: PhoneRequest, phones: PairedPhones = paired(), at now: Date = start) -> PhoneGate.Pass? {
    PhoneGate.check(request, rule: PhoneGate.Rule(host: host), phones: phones, now: now)
}

@Test func aCompleteRequestPasses() {
    guard case .phone = pass(request()) else { Issue.record("refused"); return }
    #expect(pass(request("GET", "/")) == .page)
    #expect(pass(request("POST", "/pair")) == .pairing(login: login))
}

@Test(arguments: ["host", "origin", PhoneGate.loginHeader, "cookie"])
func eachMissingOrWrongHeaderIsRefused(_ name: String) {
    for value in [nil, "", "wrong"] {
        var changed = request()
        changed.headers[name] = value
        #expect(pass(changed) == nil)
    }
}

@Test func theKeyBelongsToOneLoginAndEnds() {
    var other = request()
    other.headers[PhoneGate.loginHeader] = "other@example.com"
    #expect(pass(other) == nil)
    #expect(pass(request(), at: start.addingTimeInterval(PhoneLimits.keyIdleSeconds - 1)) != nil)
    #expect(pass(request(), at: start.addingTimeInterval(PhoneLimits.keyIdleSeconds)) == nil)
    var phones = paired()
    phones.list.forEach { phones.remove($0.id) }
    #expect(pass(request(), phones: phones) == nil)
}

@Test func onlyPairingWorksWithoutAKey() {
    for (method, path) in [("GET", "/api/state"), ("POST", "/api/start"), ("GET", "/pair"), ("GET", "/other"), ("POST", "/")] {
        var open = request(method, path)
        open.headers["cookie"] = nil
        #expect(pass(open) == nil)
    }
}

@Test func onlyTailscaleNamesAreHosts() {
    #expect(PhoneGate.cleanHost(" https://My-Mac.tail1234.ts.net/ ") == host)
    for bad in ["", "example.com", "ts.net", ".ts.net", "a..ts.net", "http://a.ts.net", "a.ts.net:443", "a.ts.net/x", "a.ts.net.evil.com", "-a.ts.net"] {
        #expect(PhoneGate.cleanHost(bad) == nil, "\(bad)")
    }
}

@Test func tooManyRequestsMustWait() {
    var limit = PhoneRateLimit()
    let answers = (0 ... PhoneLimits.requestsPerSecond).map { _ in limit.allow(at: start) }
    #expect(answers.filter { $0 }.count == PhoneLimits.requestsPerSecond)
    let later = limit.allow(at: start.addingTimeInterval(1))
    #expect(later)
}

// MARK: Pairing

@Test func aCodeWorksOnce() throws {
    var pairing = PhonePairing()
    let codeAnswer = pairing.start(now: start)
    let code = try #require(codeAnswer)
    #expect(code.count == 32)
    let usedAnswer = pairing.use(code: code, login: login, name: "Phone", now: start)
    let used = try #require(usedAnswer)
    #expect(pairing.waiting?.number == used.number)
    let result1 = pairing.use(code: code, login: login, name: "Phone", now: start)
    #expect(result1 == nil)
    let result2 = pairing.status(ticket: used.ticket, login: login, now: start)
    #expect(result2 == .waiting)
    pairing.approve(now: start)
    let result3 = pairing.status(ticket: used.ticket, login: "other", now: start)
    #expect(result3 == .refused)
    guard case .paired(let key, login, "Phone") = pairing.status(ticket: used.ticket, login: login, now: start) else {
        Issue.record("not paired"); return
    }
    #expect(key.count == 64)
    let result4 = pairing.status(ticket: used.ticket, login: login, now: start)
    #expect(result4 == .refused)
}

@Test func anOldCodeAndGuessesFail() throws {
    var pairing = PhonePairing()
    let oldAnswer = pairing.start(now: start)
    let old = try #require(oldAnswer)
    let result5 = pairing.use(code: old, login: login, name: "", now: start.addingTimeInterval(61))
    #expect(result5 == nil)
    let codeAnswer = pairing.start(now: start)
    let code = try #require(codeAnswer)
    for _ in 0 ..< PhoneLimits.wrongCodes { _ = pairing.use(code: "guess", login: login, name: "", now: start) }
    let result6 = pairing.use(code: code, login: login, name: "", now: start)
    #expect(result6 == nil)
}

@Test func withoutTheClickNobodyIsPaired() throws {
    var pairing = PhonePairing()
    let codeAnswer = pairing.start(now: start)
    let code = try #require(codeAnswer)
    let usedAnswer = pairing.use(code: code, login: login, name: "", now: start)
    let used = try #require(usedAnswer)
    let late = start.addingTimeInterval(PhoneLimits.confirmSeconds + 1)
    pairing.approve(now: late)
    let result7 = pairing.status(ticket: used.ticket, login: login, now: late)
    #expect(result7 == .refused)
}

// MARK: HTTP

private func read(_ text: String) -> PhoneRequestReader.Result {
    var reader = PhoneRequestReader()
    return reader.append(Data(text.utf8))
}

@Test func aRequestCanArriveInPieces() {
    let bytes = Data("POST /pair HTTP/1.1\r\nHost: \(host)\r\nContent-Length: 2\r\n\r\n{}".utf8)
    var reader = PhoneRequestReader()
    for byte in bytes.dropLast() {
        let part = reader.append(Data([byte]))
        #expect(part == .needMore)
    }
    let whole = reader.append(Data(bytes.suffix(1)))
    #expect(whole == .complete(PhoneRequest(
        method: "POST", path: "/pair", headers: ["host": host, "content-length": "2"], body: Data("{}".utf8)
    )))
}

@Test(arguments: [
    "nonsense\r\n\r\n", "GET / HTTP/1.0\r\n\r\n", "PUT / HTTP/1.1\r\n\r\n", "GET /a?b=1 HTTP/1.1\r\n\r\n",
    "GET /%2e HTTP/1.1\r\n\r\n", "GET http://a/ HTTP/1.1\r\n\r\n", "POST / HTTP/1.1\r\n\r\n",
    "GET / HTTP/1.1\r\nHost: a\r\nHost: b\r\n\r\n", "GET / HTTP/1.1\r\nCookie: a\r\ncookie: b\r\n\r\n",
    "POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n", "POST / HTTP/1.1\r\nContent-Length: -1\r\n\r\n",
    "POST / HTTP/1.1\r\nContent-Length: 99999999\r\n\r\n", "POST / HTTP/1.1\r\nContent-Length: 1\r\n\r\nab",
    "GET / HTTP/1.1\r\nA: b\r\n folded\r\n\r\n", "GET / HTTP/1.1\r\nA: b\u{0}\r\n\r\n", "GET / HTTP/1.1\nHost: a\r\n\r\n",
])
func brokenHTTPIsRefused(_ text: String) {
    guard case .bad = read(text) else { Issue.record("accepted: \(text)"); return }
}

@Test func endlessHeadersAreRefused() {
    #expect(read(String(repeating: "a", count: PhoneLimits.maxHeaderBytes + 1)) == .bad(status: 431))
}

@Test func aLineBreakCannotAddAHeader() {
    var response = PhoneResponse.json([:])
    response.headers["X-Test"] = "a\r\nEvil: 1"
    #expect(!String(decoding: response.encoded(), as: UTF8.self).contains("Evil"))
}
