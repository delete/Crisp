import XCTest
import CoreGraphics

final class MirroredCursorActivityTests: XCTestCase {
    private let frames: [CGDirectDisplayID: CGRect] = [
        6: CGRect(x: -2880, y: 0, width: 2880, height: 1620),
        7: CGRect(x: 0, y: 0, width: 2880, height: 1620)
    ]

    func testCrossingBetweenMirroredDisplaysSelectsOnlyTheCurrentSource() {
        var activity = MirroredCursorActivity()
        XCTAssertEqual(activity.source(at: CGPoint(x: -1, y: 300), time: 1, frames: frames), 6)
        XCTAssertEqual(activity.source(at: CGPoint(x: 1, y: 300), time: 1.01, frames: frames), 7)
    }

    func testMotionOnAnOrdinaryDisplayDoesNotRefreshAVirtualSource() {
        var activity = MirroredCursorActivity()
        XCTAssertNil(activity.source(at: CGPoint(x: 300, y: -100), time: 1, frames: frames))
    }

    func testStationaryPointerStopsRefreshingAfterPresentationTail() {
        var activity = MirroredCursorActivity()
        let point = CGPoint(x: 400, y: 300)
        XCTAssertEqual(activity.source(at: point, time: 1, frames: frames), 7)
        XCTAssertEqual(activity.source(at: point, time: 1.05, frames: frames), 7)
        XCTAssertNil(activity.source(at: point, time: 1.1, frames: frames))
        XCTAssertEqual(activity.source(at: CGPoint(x: 401, y: 300), time: 2, frames: frames), 7)
    }

    func testRemovedSourceStopsRefreshingImmediately() {
        var activity = MirroredCursorActivity()
        let point = CGPoint(x: -100, y: 300)
        XCTAssertEqual(activity.source(at: point, time: 1, frames: frames), 6)
        XCTAssertNil(activity.source(at: point, time: 1.01, frames: [7: frames[7]!]))
    }

    func testVerticallyArrangedSourceUsesScreenCoordinates() {
        var activity = MirroredCursorActivity()
        let above: [CGDirectDisplayID: CGRect] = [8: CGRect(x: 0, y: 1620, width: 2880, height: 1620)]
        XCTAssertEqual(activity.source(at: CGPoint(x: 500, y: 1800), time: 1, frames: above), 8)
        XCTAssertNil(activity.source(at: CGPoint(x: 500, y: 500), time: 1.01, frames: above))
    }

    func testNonfiniteCoordinatesAndRegressingClockDoNotKeepPixelVisible() {
        var activity = MirroredCursorActivity()
        let point = CGPoint(x: 400, y: 300)
        XCTAssertEqual(activity.source(at: point, time: 1, frames: frames), 7)
        XCTAssertNil(activity.source(at: point, time: 0.5, frames: frames))
        XCTAssertNil(activity.source(at: CGPoint(x: CGFloat.nan, y: 300), time: 1.01, frames: frames))
    }
}
