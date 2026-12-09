import AppKit
import os.log

/// Keeps WindowServer presenting a mirrored virtual source during pointer motion.
/// A click-through pixel is enough; it never draws, warps, or resizes the pointer.
/// See docs/display-notes.md (MirroredCursorService).
@MainActor
final class MirroredCursorService {
    static let shared = MirroredCursorService()
    private static let log = Logger(subsystem: "com.crisp.app", category: "mirroredcursor")
    private init() {}

    private var windows: [CGDirectDisplayID: CursorActivityWindow] = [:]
    private var frames: [CGDirectDisplayID: CGRect] = [:]
    private var observers: [NSObjectProtocol] = []
    private var timer: Timer?
    private var activity = MirroredCursorActivity()
    private var white = false

    func start() {
        guard observers.isEmpty else { return }
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { Self.shared.reconcile() }
        })
        reconcile()
    }

    func stop() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        timer?.invalidate()
        timer = nil
        windows.values.forEach { $0.close() }
        windows = [:]
        frames = [:]
        activity = MirroredCursorActivity()
    }

    func reconcile() {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success else { return }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return }
        let sources = Set(ids.prefix(Int(count)).compactMap { id -> CGDirectDisplayID? in
            let source = CGDisplayMirrorsDisplay(id)
            guard source != kCGNullDirectDisplay,
                  CGDisplayVendorNumber(source) == VirtualDisplayService.crispVirtualVendorID else { return nil }
            return source
        })
        let screens = NSScreen.screens.filter { sources.contains($0.displayID) }
        let live = Set(screens.map(\.displayID))
        for id in Array(windows.keys) where !live.contains(id) {
            windows.removeValue(forKey: id)?.close()
            Self.log.info("Stopped cursor refresh for virtual source \(id)")
        }
        frames = Dictionary(uniqueKeysWithValues: screens.map { ($0.displayID, $0.frame) })
        for screen in screens {
            let id = screen.displayID
            if windows[id] == nil {
                windows[id] = CursorActivityWindow()
                Self.log.info("Started cursor refresh for virtual source \(id)")
            }
            windows[id]?.setFrameOrigin(CGPoint(x: screen.frame.minX + 1, y: screen.frame.minY + 1))
            windows[id]?.orderFrontRegardless()
        }
        if windows.isEmpty {
            timer?.invalidate()
            timer = nil
            activity = MirroredCursorActivity()
        } else if timer == nil {
            let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
            timer.tolerance = 1.0 / 240.0
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
    }

    private func refresh() {
        let active = activity.source(at: NSEvent.mouseLocation,
                                     time: ProcessInfo.processInfo.systemUptime, frames: frames)
        white.toggle()
        for (id, window) in windows {
            if id == active {
                window.backgroundColor = white ? .white : .black
                window.alphaValue = 0.01
            } else if window.alphaValue != 0 {
                window.alphaValue = 0
            }
        }
    }
}

private final class CursorActivityWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 1, height: 1),
                   styleMask: .borderless, backing: .buffered, defer: false)
        title = "Crisp Cursor Refresh"
        isReleasedWhenClosed = false
        isOpaque = false
        hasShadow = false
        ignoresMouseEvents = true
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        level = .statusBar
        backgroundColor = .black
        alphaValue = 0
    }
}
