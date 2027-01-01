import AgentCore
import Foundation

/// Phone access on this Mac: on or off, pairing, and the check of every request.
@MainActor
final class PhoneAccess: ObservableObject {
    enum PairingStep: Equatable {
        case none
        case code(address: String, endsAt: Date)
        case confirm(PhonePairing.Waiting, endsAt: Date)
        /// The user pressed Pair, and the phone has not yet asked for its key.
        case finishing(endsAt: Date)

        var endsAt: Date? {
            switch self {
            case .none: return nil
            case .code(_, let end), .confirm(_, let end), .finishing(let end): return end
            }
        }
    }

    static let serveCommand = "tailscale serve --bg http://127.0.0.1:\(PhoneLimits.port)"
    nonisolated static let hostKey = "phoneHost"
    private static let tickSeconds: TimeInterval = 2
    /// The file and the cookie are renewed this often, not on every request.
    private static let markUsedSeconds: TimeInterval = 3600

    @Published private(set) var isOn = false
    @Published private(set) var endsAt: Date?
    @Published private(set) var pairingStep = PairingStep.none
    @Published private(set) var problem: String?
    @Published private var paired = PairedPhones()
    @Published var host: String {
        didSet { UserDefaults.standard.set(host, forKey: Self.hostKey) }
    }

    private(set) var lastPhoneAt: Date?
    var onChange: (() -> Void)?
    var onReturned: (() -> Void)?

    private let api: PhoneAPI
    private let store: PhoneStore
    private let fileQueue = DispatchQueue(label: "dev.agentterminal.phone.file")
    private let screen = ScreenLock()
    private var server: PhoneServer?
    /// The checked address. The text field can differ from it while access is off.
    private var rule: PhoneGate.Rule?
    private var pairing = PhonePairing()
    private var rate = PhoneRateLimit()
    private var tick: Timer?
    private var activity: NSObjectProtocol?
    private var wasAway = false

    init(sessions: PhoneSessions, store: PhoneStore = PhoneStore()) {
        api = PhoneAPI(sessions: sessions)
        self.store = store
        host = UserDefaults.standard.string(forKey: Self.hostKey) ?? ""
        fileQueue.async { [weak self] in
            let phones = store.load()
            Task { @MainActor in self?.paired = phones }
        }
    }

    var phones: [PairedPhone] { paired.list }

    /// The user is on the phone and not at this Mac.
    var isAway: Bool {
        guard isOn else { return false }
        let away = PhoneAway.isAway(
            lastPhoneAt: lastPhoneAt, isLocked: screen.isLocked, idleSeconds: screen.idleSeconds, now: Date()
        )
        // A request can be held between two ticks. The return must still be noticed then.
        if away { wasAway = true }
        return away
    }

    // MARK: On and off

    func turnOn() {
        guard !isOn else { return }
        guard let clean = PhoneGate.cleanHost(host) else {
            problem = "Type this Mac's Tailscale address first, such as my-mac.tail1234.ts.net."
            return
        }
        host = clean
        rule = PhoneGate.Rule(host: clean)
        problem = nil
        paired.dropOld(now: Date())
        let server = PhoneServer { [weak self] request in
            await self?.respond(to: request) ?? Self.refused
        }
        self.server = server
        server.start { [weak self, weak server] in
            guard let self, let server, server === self.server else { return }
            self.turnOff()
            self.problem = "Phone access could not start. Another program may use port \(PhoneLimits.port)."
        }
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.idleSystemSleepDisabled, .userInitiated], reason: "Phone access is on"
        )
        endsAt = Date().addingTimeInterval(TimeInterval(PhoneLimits.onSeconds))
        isOn = true
        startTick()
        Log.phone.info("phone access on")
        onChange?()
    }

    func turnOff() {
        guard isOn else { return }
        isOn = false
        endsAt = nil
        rule = nil
        lastPhoneAt = nil
        server?.stop()
        server = nil
        cancelPairing()
        tick?.invalidate()
        tick = nil
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        noticeReturn()
        Log.phone.info("phone access off")
        onChange?()
    }

    private func startTick() {
        let timer = Timer(timeInterval: Self.tickSeconds, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkTime() }
        }
        // Also while a menu or a dialog is open.
        RunLoop.main.add(timer, forMode: .common)
        tick = timer
    }

    /// Compares dates, because a long timer stands still while the Mac sleeps.
    private func checkTime() {
        let now = Date()
        if let endsAt, now >= endsAt {
            turnOff()
            problem = "Phone access turned off after \(Int(PhoneLimits.onSeconds) / 3600) hours."
            return
        }
        if let end = pairingStep.endsAt, now >= end {
            cancelPairing()
            problem = "Pairing took too long. Try again."
        }
        noticeReturn()
    }

    private func noticeReturn() {
        guard wasAway, !isAway else { return }
        wasAway = false
        onReturned?()
    }

    // MARK: Pairing and phones

    func startPairing() {
        guard isOn, let rule else { return }
        problem = nil
        let now = Date()
        guard let code = pairing.start(now: now) else {
            cancelPairing()
            problem = "A safe code could not be made. Try again."
            return
        }
        pairingStep = .code(
            address: "https://\(rule.host)/#\(code)",
            endsAt: now.addingTimeInterval(TimeInterval(PhoneLimits.codeSeconds))
        )
    }

    func confirmPairing() {
        guard case .confirm(_, let end) = pairingStep else { return }
        let now = Date()
        guard now < end else {
            cancelPairing()
            problem = "Pairing took too long. Try again."
            return
        }
        pairing.approve(now: now)
        pairingStep = .finishing(endsAt: now.addingTimeInterval(TimeInterval(PhoneLimits.confirmSeconds)))
    }

    func cancelPairing() {
        pairing.cancel()
        pairingStep = .none
    }

    /// Works at once. The file only follows.
    func remove(_ id: UUID) {
        paired.remove(id)
        savePhones()
        Log.phone.info("phone removed")
    }

    private func savePhones() {
        let phones = paired
        fileQueue.async { [store, weak self] in
            guard !store.save(phones) else { return }
            Task { @MainActor in
                self?.problem = "The list of phones could not be saved. After a restart, the old list is used."
            }
        }
    }

    // MARK: Requests

    /// The same answer for every reason, so it tells a stranger nothing.
    private static let refused = PhoneResponse.problem(403, "Not allowed.")

    private func respond(to request: PhoneRequest) async -> PhoneResponse {
        let now = Date()
        guard isOn, let rule, let endsAt, now < endsAt else { return Self.refused }
        guard rate.allow(at: now) else { return .problem(429, "Too many requests. Wait a moment.") }
        guard let pass = PhoneGate.check(request, rule: rule, phones: paired, now: now) else {
            Log.phone.debug("phone request refused")
            return Self.refused
        }
        switch pass {
        case .page:
            return PhonePage.response
        case .pairing(let login):
            return pair(request, login: login, now: now)
        case .phone(let id, _):
            lastPhoneAt = now
            let cookie = renewKey(of: id, request: request, now: now)
            var response = await api.handle(request)
            // It may have been removed while this ran.
            guard isOn, paired.list.contains(where: { $0.id == id }) else { return Self.refused }
            if let cookie { response.headers["Set-Cookie"] = cookie }
            return response
        }
    }

    /// The key ends 30 days after the last use, so the phone's cookie must move along with it.
    private func renewKey(of id: UUID, request: PhoneRequest, now: Date) -> String? {
        guard let phone = paired.list.first(where: { $0.id == id }),
              now.timeIntervalSince(phone.lastUsedAt) >= Self.markUsedSeconds
        else { return nil }
        paired.markUsed(id, now: now)
        savePhones()
        return request.cookie(PhoneGate.cookieName).map(Self.keyCookie)
    }

    private static func keyCookie(_ key: String) -> String {
        "\(PhoneGate.cookieName)=\(key); Path=/; Secure; HttpOnly; SameSite=Strict; Max-Age=\(Int(PhoneLimits.keyIdleSeconds))"
    }

    private func pair(_ request: PhoneRequest, login: String, now: Date) -> PhoneResponse {
        guard request.headers["content-type"]?.lowercased().hasPrefix("application/json") == true else {
            return .problem(415, "This request is not valid.")
        }
        guard let body = try? JSONSerialization.jsonObject(with: request.body) as? [String: Any] else {
            return .problem(400, "This request is not valid.")
        }
        return request.path == "/pair"
            ? useCode(body, login: login, now: now)
            : pairingStatus(body, login: login, now: now)
    }

    private func useCode(_ body: [String: Any], login: String, now: Date) -> PhoneResponse {
        guard let code = body["code"] as? String else { return Self.refused }
        let used = pairing.use(code: code, login: login, name: body["name"] as? String ?? "", now: now)
        guard let used, let waiting = pairing.waiting else {
            stopIfPairingEnded(now: now)
            return Self.refused
        }
        pairingStep = .confirm(waiting, endsAt: now.addingTimeInterval(TimeInterval(PhoneLimits.confirmSeconds)))
        return .json(["number": used.number, "ticket": used.ticket])
    }

    /// Too many wrong codes end the pairing. The window must not keep showing a dead code.
    private func stopIfPairingEnded(now: Date) {
        guard case .code = pairingStep, !pairing.showsCode(at: now) else { return }
        cancelPairing()
        problem = "Pairing stopped, because the code was wrong or too old. Try again."
    }

    private func pairingStatus(_ body: [String: Any], login: String, now: Date) -> PhoneResponse {
        guard let ticket = body["ticket"] as? String else { return Self.refused }
        switch pairing.status(ticket: ticket, login: login, now: now) {
        case .waiting:
            return .json(["state": "waiting"])
        case .refused:
            return .json(["state": "refused"])
        case .paired(let key, let login, let name):
            _ = paired.add(login: login, name: name, keyHash: PhoneSecret.hash(key), now: now)
            savePhones()
            pairingStep = .none
            Log.phone.info("phone paired")
            var response = PhoneResponse.json(["state": "paired"])
            response.headers["Set-Cookie"] = Self.keyCookie(key)
            return response
        }
    }
}
