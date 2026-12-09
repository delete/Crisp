import Foundation

/// Read failures belong to a physical display UUID, not the IDs macOS reuses on hotplug.
/// Rebuilding channel mappings must not reset this state: that defeats the cooldown in a loop.
struct DDCReadQuarantine {
    enum Status: Equatable { case allowed, expired, quarantined }

    static let interval: TimeInterval = 600
    static let slowAttemptMs = 3000.0
    private static let failureThreshold = 6
    private var failures: [String: Int] = [:]
    private var until: [String: Date] = [:]

    mutating func status(for uuid: String, now: Date = Date()) -> Status {
        guard let deadline = until[uuid] else { return .allowed }
        guard now >= deadline else { return .quarantined }
        reset(uuid)
        return .expired
    }

    /// Returns the failure count only when a new quarantine starts.
    mutating func recordFailure(for uuid: String, durationMs: Double, now: Date = Date()) -> Int? {
        guard status(for: uuid, now: now) != .quarantined else { return nil }
        var count = failures[uuid, default: 0] + 1
        if durationMs >= Self.slowAttemptMs { count = max(count, Self.failureThreshold) }
        failures[uuid] = count
        guard count >= Self.failureThreshold else { return nil }
        until[uuid] = now.addingTimeInterval(Self.interval)
        return count
    }

    mutating func recordSuccess(for uuid: String) {
        failures.removeValue(forKey: uuid)
    }

    /// An explicit user retry may clear the cooldown; a display-list refresh may not.
    mutating func reset(_ uuid: String) {
        failures.removeValue(forKey: uuid)
        until.removeValue(forKey: uuid)
    }
}
