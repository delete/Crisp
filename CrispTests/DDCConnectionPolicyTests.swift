import XCTest

final class DDCConnectionPolicyTests: XCTestCase {
    private let hub = DDCConnectionPolicy.Connection(uuid: "hub-monitor", fingerprint: "dell/model/hub")
    private let direct = DDCConnectionPolicy.Connection(uuid: "direct-monitor", fingerprint: "dell/model/hdmi")

    func testLaunchOverrideBlocksEveryMonitorBeforeAnyProbe() {
        var policy = DDCConnectionPolicy(disabledForLaunch: true)
        policy.updateConnections([2: hub, 3: direct])

        XCTAssertNil(policy.operation(for: 2))
        XCTAssertNil(policy.operation(for: 3))
        policy.setDisabled(true, for: hub.uuid)
        XCTAssertEqual(policy.disabledUUIDs, [hub.uuid])
    }

    func testSavedBlockSurvivesRelaunchAndIDReassignment() {
        var first = DDCConnectionPolicy()
        first.updateConnections([2: hub, 3: direct])
        first.setDisabled(true, for: hub.uuid)

        var relaunched = DDCConnectionPolicy(disabledUUIDs: first.disabledUUIDs)
        relaunched.updateConnections([8: hub, 2: direct])
        XCTAssertNil(relaunched.operation(for: 8))
        XCTAssertNotNil(relaunched.operation(for: 2))
    }

    func testDisablingRejectsQueuedOperationEvenAfterReenabling() throws {
        var policy = DDCConnectionPolicy()
        policy.updateConnections([2: hub])
        let queued = try XCTUnwrap(policy.operation(for: 2))

        policy.setDisabled(true, for: hub.uuid)
        XCTAssertFalse(policy.allows(queued))
        policy.setDisabled(false, for: hub.uuid)
        XCTAssertFalse(policy.allows(queued))
        XCTAssertNotNil(policy.operation(for: 2))
    }

    func testReconnectWithSameIDRejectsOldProbe() throws {
        var policy = DDCConnectionPolicy()
        policy.updateConnections([2: hub])
        let delayedProbe = try XCTUnwrap(policy.operation(for: 2))

        policy.updateConnections([:])
        policy.updateConnections([2: hub])
        XCTAssertFalse(policy.allows(delayedProbe))
        XCTAssertNotNil(policy.operation(for: 2))
    }

    func testReusedIDAndMovedConnectionRejectOldOperations() throws {
        var policy = DDCConnectionPolicy()
        policy.updateConnections([2: hub])
        let old = try XCTUnwrap(policy.operation(for: 2))
        policy.updateConnections([2: direct])
        XCTAssertFalse(policy.allows(old))

        let beforeMove = try XCTUnwrap(policy.operation(for: 2))
        policy.updateConnections([2: .init(uuid: direct.uuid, fingerprint: "dell/model/another-port")])
        XCTAssertFalse(policy.allows(beforeMove))
    }

    func testUnrelatedHotplugKeepsHealthyMonitorOperationValid() throws {
        var policy = DDCConnectionPolicy()
        policy.updateConnections([3: direct])
        let operation = try XCTUnwrap(policy.operation(for: 3))
        policy.updateConnections([2: hub, 3: direct])
        XCTAssertTrue(policy.allows(operation))
        policy.updateConnections([3: direct])
        XCTAssertTrue(policy.allows(operation))
    }

    func testUnknownDisplayFailsClosed() {
        let policy = DDCConnectionPolicy()
        XCTAssertNil(policy.operation(for: 99))
    }
}
