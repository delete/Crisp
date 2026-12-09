import XCTest

final class AssociatedVirtualDisplayPolicyTests: XCTestCase {
    private func action(associated: Bool = true, active: Bool = true, online: Bool = false,
                        paused: Bool = false, disconnected: Bool = false,
                        otherDisplay: Bool = true) -> AssociatedVirtualDisplayPolicy.Action {
        AssociatedVirtualDisplayPolicy.action(hasAssociation: associated, isActive: active, targetOnline: online,
            isPaused: paused, wasDisconnected: disconnected, hasOtherActiveDisplay: otherDisplay)
    }

    func testUnplugSuspendsTheAssociatedVirtualSoWindowsCanMigrate() {
        XCTAssertEqual(action(), .suspend)
    }

    func testStandaloneVirtualDisplaysRemainAvailableWithoutAPhysicalTarget() {
        XCTAssertEqual(action(associated: false), .none)
    }

    func testTheLastActiveDesktopIsNeverDestroyed() {
        XCTAssertEqual(action(otherDisplay: false), .none)
    }

    func testReconnectRestoresAnAutomaticallyPausedDisplay() {
        XCTAssertEqual(action(active: false, online: true, paused: true, disconnected: true), .resume)
    }

    func testPausedDisplayWaitsUntilItsTargetIsBack() {
        XCTAssertEqual(action(active: false, paused: true, disconnected: true), .none)
    }

    func testExplicitlyDeactivatedDisplayDoesNotResumeOnReconnect() {
        XCTAssertEqual(action(active: false, online: true), .none)
    }

    func testRetainedLastDesktopGetsItsMirrorBackWhenTheTargetReturns() {
        XCTAssertEqual(action(online: true, disconnected: true, otherDisplay: false), .restore)
    }

    func testAnUnchangedOnlineDisplayDoesNotTriggerRepeatedConfigurations() {
        XCTAssertEqual(action(online: true), .none)
    }
}
