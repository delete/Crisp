import XCTest

final class DDCReadQuarantineTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1000)

    func testSixFastFailuresStartCooldown() {
        var quarantine = DDCReadQuarantine()
        for _ in 0..<5 {
            XCTAssertNil(quarantine.recordFailure(for: "hub", durationMs: 100, now: now))
        }
        XCTAssertEqual(quarantine.status(for: "hub", now: now), .allowed)
        XCTAssertEqual(quarantine.recordFailure(for: "hub", durationMs: 100, now: now), 6)
        XCTAssertEqual(quarantine.status(for: "hub", now: now), .quarantined)
        XCTAssertEqual(quarantine.status(for: "direct", now: now), .allowed)
    }

    func testOneSlowFailureStartsCooldown() {
        var quarantine = DDCReadQuarantine()
        XCTAssertNotNil(quarantine.recordFailure(for: "hub", durationMs: 6000, now: now))
        XCTAssertEqual(quarantine.status(for: "hub", now: now), .quarantined)
    }

    func testCooldownSurvivesRemovalAndReconnectWithDifferentID() throws {
        var policy = DDCConnectionPolicy()
        var quarantine = DDCReadQuarantine()
        let monitor = DDCConnectionPolicy.Connection(uuid: "hub", fingerprint: "usb-c/hdmi")
        policy.updateConnections([2: monitor])
        let original = try XCTUnwrap(policy.operation(for: 2))
        _ = quarantine.recordFailure(for: original.uuid, durationMs: 6000, now: now)

        policy.updateConnections([:])
        policy.updateConnections([9: monitor])
        let reconnected = try XCTUnwrap(policy.operation(for: 9))
        XCTAssertEqual(quarantine.status(for: reconnected.uuid, now: now.addingTimeInterval(1)), .quarantined)
    }

    func testExpiryStartsFreshFailureWindow() {
        var quarantine = DDCReadQuarantine()
        _ = quarantine.recordFailure(for: "hub", durationMs: 6000, now: now)
        let later = now.addingTimeInterval(DDCReadQuarantine.interval)

        XCTAssertEqual(quarantine.status(for: "hub", now: later), .expired)
        XCTAssertNil(quarantine.recordFailure(for: "hub", durationMs: 100, now: later))
        XCTAssertEqual(quarantine.status(for: "hub", now: later), .allowed)
    }

    func testFailureReturningAfterIDReuseQuarantinesOriginalMonitorOnly() throws {
        var policy = DDCConnectionPolicy()
        var quarantine = DDCReadQuarantine()
        policy.updateConnections([2: .init(uuid: "hub", fingerprint: "hub-port")])
        let inFlight = try XCTUnwrap(policy.operation(for: 2))

        policy.updateConnections([2: .init(uuid: "direct", fingerprint: "hdmi-port")])
        XCTAssertFalse(policy.allows(inFlight))
        _ = quarantine.recordFailure(for: inFlight.uuid, durationMs: 6000, now: now)
        XCTAssertEqual(quarantine.status(for: "hub", now: now), .quarantined)
        XCTAssertEqual(quarantine.status(for: "direct", now: now), .allowed)
    }

    func testSuccessResetsConsecutiveFailures() {
        var quarantine = DDCReadQuarantine()
        for _ in 0..<5 { _ = quarantine.recordFailure(for: "hub", durationMs: 100, now: now) }
        quarantine.recordSuccess(for: "hub")
        XCTAssertNil(quarantine.recordFailure(for: "hub", durationMs: 100, now: now))
        XCTAssertEqual(quarantine.status(for: "hub", now: now), .allowed)
    }

    func testExplicitRetryClearsCooldown() {
        var quarantine = DDCReadQuarantine()
        _ = quarantine.recordFailure(for: "hub", durationMs: 6000, now: now)
        quarantine.reset("hub")
        XCTAssertEqual(quarantine.status(for: "hub", now: now), .allowed)
    }
}
