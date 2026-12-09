import CoreGraphics

/// Only refresh a mirrored source while its pointer is moving, plus a short tail
/// so the last movement is presented. Coordinates are AppKit screen points.
struct MirroredCursorActivity {
    private var lastLocation: CGPoint?
    private var lastMovement: Double?

    mutating func source(at location: CGPoint, time: Double,
                         frames: [CGDirectDisplayID: CGRect]) -> CGDirectDisplayID? {
        guard location.x.isFinite, location.y.isFinite, time.isFinite else { return nil }
        if location != lastLocation {
            lastLocation = location
            lastMovement = time
        }
        guard let lastMovement, time >= lastMovement, time - lastMovement < 0.08 else { return nil }
        return frames.keys.sorted().first { frames[$0]?.contains(location) == true }
    }
}
