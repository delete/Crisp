/// Coalesces lock, display sleep and the normal wake restore into one recovery.
/// Times use system uptime; topology changes defer the attempt until the link settles.
struct VirtualMirrorRecovery {
    enum Suspension: Hashable, Sendable { case screenLock, displaySleep, wakeRestoration }

    private var suspensions: Set<Suspension> = []
    private var generation: UInt64 = 0
    private var running: UInt64?
    private var pending = false
    private var resumedAt: Double?
    private var topologyChangedAt: Double?

    var isSuspended: Bool { !suspensions.isEmpty }
    var shouldWait: Bool { pending && suspensions.isEmpty && resumedAt != nil && running == nil }

    mutating func suspend(_ reason: Suspension) {
        guard suspensions.insert(reason).inserted else { return }
        generation &+= 1
        pending = true
        resumedAt = nil
    }

    mutating func resume(_ reason: Suspension, at time: Double) {
        guard time.isFinite, suspensions.remove(reason) != nil else { return }
        if suspensions.isEmpty && pending { resumedAt = time }
    }

    mutating func topologyChanged(at time: Double) {
        if time.isFinite { topologyChangedAt = time }
    }

    mutating func begin(at time: Double, configurationInFlight: Bool = false) -> UInt64? {
        guard !configurationInFlight, shouldWait, time.isFinite, let resumedAt, time - resumedAt >= 2,
              topologyChangedAt.map({ time - $0 >= 1 }) ?? true else { return nil }
        pending = false
        running = generation
        return generation
    }

    func isCurrent(_ token: UInt64) -> Bool {
        token == generation && suspensions.isEmpty
    }

    mutating func finish(_ token: UInt64) {
        if running == token { running = nil }
    }
}
