import XCTest

final class VirtualMirrorRecoveryTests: XCTestCase {
    func testLaunchAndOrdinaryTopologyChangesDoNotResetMirrors() {
        var recovery = VirtualMirrorRecovery()
        recovery.topologyChanged(at: 0)
        XCTAssertFalse(recovery.shouldWait)
        XCTAssertNil(recovery.begin(at: 100))
    }

    func testLockOnlyCycleWaitsForUnlockAndSettling() {
        var recovery = VirtualMirrorRecovery()
        recovery.suspend(.screenLock)
        XCTAssertTrue(recovery.isSuspended)
        XCTAssertFalse(recovery.shouldWait)
        XCTAssertNil(recovery.begin(at: 100))
        recovery.resume(.screenLock, at: 100)
        XCTAssertFalse(recovery.isSuspended)
        XCTAssertNil(recovery.begin(at: 101))
        XCTAssertNotNil(recovery.begin(at: 102))
    }

    func testWakeAndUnlockWaitForEverySuspensionToEnd() {
        var recovery = VirtualMirrorRecovery()
        recovery.suspend(.screenLock)
        recovery.suspend(.displaySleep)
        recovery.suspend(.wakeRestoration)
        recovery.resume(.displaySleep, at: 10)
        recovery.resume(.screenLock, at: 11)
        XCTAssertTrue(recovery.isSuspended)
        XCTAssertNil(recovery.begin(at: 100))
        recovery.resume(.wakeRestoration, at: 100)
        XCTAssertFalse(recovery.isSuspended)
        XCTAssertNil(recovery.begin(at: 101))
        XCTAssertNotNil(recovery.begin(at: 102))
    }

    func testLinkTrainingDefersTheAttemptUntilTopologyIsQuiet() {
        var recovery = VirtualMirrorRecovery()
        recovery.suspend(.displaySleep)
        recovery.resume(.displaySleep, at: 0)
        recovery.topologyChanged(at: 10)
        XCTAssertNil(recovery.begin(at: 10.5))
        XCTAssertNotNil(recovery.begin(at: 11))
    }

    func testVirtualCreationMustFinishBeforeTheRecoveryAttemptIsConsumed() {
        var recovery = VirtualMirrorRecovery()
        recovery.suspend(.displaySleep)
        recovery.resume(.displaySleep, at: 0)
        XCTAssertNil(recovery.begin(at: 10, configurationInFlight: true))
        XCTAssertTrue(recovery.shouldWait)
        XCTAssertNotNil(recovery.begin(at: 10, configurationInFlight: false))
    }

    func testDuplicateEventsDoNotScheduleAnotherRecovery() {
        var recovery = VirtualMirrorRecovery()
        recovery.suspend(.screenLock)
        recovery.suspend(.screenLock)
        recovery.resume(.screenLock, at: 0)
        recovery.resume(.screenLock, at: 1)
        let token = recovery.begin(at: 2)!
        XCTAssertNil(recovery.begin(at: 3))
        recovery.finish(token)
        recovery.resume(.screenLock, at: 10)
        XCTAssertFalse(recovery.shouldWait)
        XCTAssertNil(recovery.begin(at: 20))
    }

    func testRecoveryScreenChangesDoNotCauseAConfigurationLoop() {
        var recovery = VirtualMirrorRecovery()
        recovery.suspend(.displaySleep)
        recovery.resume(.displaySleep, at: 0)
        let token = recovery.begin(at: 2)!
        recovery.topologyChanged(at: 3)
        recovery.finish(token)
        XCTAssertFalse(recovery.shouldWait)
        XCTAssertNil(recovery.begin(at: 100))
    }

    func testRelockingInvalidatesTheInFlightCycle() {
        var recovery = VirtualMirrorRecovery()
        recovery.suspend(.screenLock)
        recovery.resume(.screenLock, at: 0)
        let old = recovery.begin(at: 2)!
        recovery.suspend(.screenLock)
        XCTAssertFalse(recovery.isCurrent(old))
        recovery.resume(.screenLock, at: 3)
        XCTAssertNil(recovery.begin(at: 5))
        recovery.finish(old)
        let next = recovery.begin(at: 5)!
        XCTAssertNotEqual(next, old)
        XCTAssertTrue(recovery.isCurrent(next))
    }

    func testInvalidOrEarlierTimesCannotStartRecovery() {
        var recovery = VirtualMirrorRecovery()
        recovery.suspend(.screenLock)
        recovery.resume(.screenLock, at: .nan)
        XCTAssertFalse(recovery.shouldWait)
        recovery.resume(.screenLock, at: 10)
        XCTAssertNil(recovery.begin(at: .infinity))
        XCTAssertNil(recovery.begin(at: 0))
        recovery.topologyChanged(at: 20)
        XCTAssertNil(recovery.begin(at: 19))
        XCTAssertNotNil(recovery.begin(at: 21))
    }
}
