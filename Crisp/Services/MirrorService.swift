import CoreGraphics
import ApplicationServices
import Foundation
import os.log

/// Provides hardware-level screen mirroring via CGDisplayConfiguration API.
final class MirrorService: @unchecked Sendable {
    static let shared = MirrorService()
    private static let log = Logger(subsystem: "com.crisp.app", category: "mirror")
    private static let savedKey = "crisp.virtualMirrorAssociations"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private struct Association: Codable {
        let targetUUID: String
        let x: Int32
        let y: Int32
    }

    private var associations: [String: Association] {
        get {
            guard let data = defaults.data(forKey: Self.savedKey),
                  let saved = try? JSONDecoder().decode([String: Association].self, from: data) else { return [:] }
            return saved
        }
        set {
            guard let data = try? JSONEncoder().encode(newValue) else { return }
            defaults.set(data, forKey: Self.savedKey)
        }
    }

    // MARK: - Query

    /// Returns the source display that `displayID` is mirroring, or nil if not mirroring.
    func mirrorSource(for displayID: CGDirectDisplayID) -> CGDirectDisplayID? {
        let source = CGDisplayMirrorsDisplay(displayID)
        guard source != kCGNullDirectDisplay else { return nil }
        return source
    }

    /// Returns true when `displayID` is currently mirroring another display.
    func isMirroring(_ displayID: CGDirectDisplayID) -> Bool {
        mirrorSource(for: displayID) != nil
    }

    // MARK: - Enable

    /// Makes `target` mirror `source`, timeout-guarded via `CGHelpers.runWithTimeout` so
    /// `CGCompleteDisplayConfiguration` cannot block WindowServer IPC forever.
    @discardableResult
    func enableMirror(source: CGDirectDisplayID, target: CGDirectDisplayID,
                      origin: CGPoint? = nil, remember: Bool = true) async -> Bool {
        // Mirroring a display onto itself is invalid and causes undefined CG behaviour.
        guard source != target, source != kCGNullDirectDisplay, target != kCGNullDirectDisplay,
              CGDisplayIsOnline(source) != 0, CGDisplayIsOnline(target) != 0 else {
            return false
        }
        // Keep a virtual source at the selected HiDPI size and at the receiving
        // panel's position. Doing this in one transaction avoids a second mode
        // change on the mirror target, which can alter its coordinate mapping.
        let virtual = CGDisplayVendorNumber(source) == CrispVirtualDisplayIdentity.vendorID
        if virtual, CGDisplayVendorNumber(target) != CrispVirtualDisplayIdentity.vendorID {
            let matched = await ColorProfileService.shared.synchronizeVirtualMirrorProfile(source: source, target: target)
            if !matched {
                Self.log.notice("Could not synchronize color profile for virtual source \(source) and display \(target)")
            }
        }
        let success = await CGHelpers.runWithTimeout(seconds: 10, fallback: false) {
            guard CGDisplayIsOnline(source) != 0, CGDisplayIsOnline(target) != 0 else { return false }
            var config: CGDisplayConfigRef?
            guard CGBeginDisplayConfiguration(&config) == .success,
                  let cfg = config else { return false }
            let prepared = virtual
                ? Self.configureVirtualMirrors(source: source, target: target, origin: origin, in: cfg)
                : CGConfigureDisplayMirrorOfDisplay(cfg, target, source) == .success
            guard prepared else {
                CGCancelDisplayConfiguration(cfg)
                return false
            }
            let result = CGCompleteDisplayConfiguration(cfg, .forSession)
            if result != .success {
                CGCancelDisplayConfiguration(cfg)
                return false
            }
            return true
        }
        if success && virtual && remember { rememberVirtualMirrors() }
        return success
    }

    /// A second mirror can reset the first target to 800x600 even though its
    /// virtual source still reports the selected HiDPI mode. Preserve all Crisp
    /// virtual sources together, without merging their mirror relationships.
    private static func configureVirtualMirrors(source: CGDirectDisplayID, target: CGDirectDisplayID,
                                                origin requestedOrigin: CGPoint?, in config: CGDisplayConfigRef) -> Bool {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success else { return false }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return false }
        var sources = Set<CGDirectDisplayID>()
        var origins: [CGDirectDisplayID: CGPoint] = [:]
        for id in ids.prefix(Int(count)) where id != target {
            let mirroredSource = CGDisplayMirrorsDisplay(id)
            if id != source, mirroredSource == kCGNullDirectDisplay, CGDisplayIsActive(id) != 0 {
                origins[id] = CGDisplayBounds(id).origin
            }
            if mirroredSource != kCGNullDirectDisplay,
               CGDisplayVendorNumber(mirroredSource) == CrispVirtualDisplayIdentity.vendorID {
                sources.insert(mirroredSource)
            }
        }
        let alreadyMirrored = CGDisplayMirrorsDisplay(target) == source || sources.contains(source)
        let origin = requestedOrigin ?? CGDisplayBounds(alreadyMirrored ? source : target).origin
        sources.insert(source)
        var modes: [CGDirectDisplayID: CGDisplayMode] = [:]
        for id in sources {
            guard let mode = CGDisplayCopyDisplayMode(id) else { return false }
            modes[id] = mode
            origins[id] = id == source ? origin : CGDisplayBounds(id).origin
        }
        // Re-declaring the other relationships here can merge independent
        // mirror sets. Change only the requested relationship; preserve the
        // existing sources' modes and positions in the same transaction.
        guard CGConfigureDisplayMirrorOfDisplay(config, target, source) == .success else { return false }
        for id in sources.sorted() {
            guard let mode = modes[id],
                  CGConfigureDisplayWithDisplayMode(config, id, mode, nil) == .success else { return false }
        }
        for id in origins.keys.sorted() {
            guard let origin = origins[id],
                  CGConfigureDisplayOrigin(config, id, Int32(origin.x), Int32(origin.y)) == .success else { return false }
        }
        return true
    }

    /// CG UUIDs of virtual displays change on Apple Silicon. Associate their
    /// stable product/serial identity with the physical target's persistent UUID.
    private func rememberVirtualMirrors() {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success else { return }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return }
        var saved = associations
        for target in ids.prefix(Int(count)) {
            let source = CGDisplayMirrorsDisplay(target)
            guard source != kCGNullDirectDisplay,
                  CGDisplayVendorNumber(source) == CrispVirtualDisplayIdentity.vendorID,
                  CGDisplayVendorNumber(target) != CrispVirtualDisplayIdentity.vendorID,
                  let uuid = CGDisplayCreateUUIDFromDisplayID(target)?.takeRetainedValue(),
                  let targetUUID = CFUUIDCreateString(nil, uuid) as String? else { continue }
            let origin = CGDisplayBounds(source).origin
            saved[Self.identity(of: source)] = Association(
                targetUUID: targetUUID, x: Int32(origin.x), y: Int32(origin.y))
        }
        associations = saved
    }

    func restoreVirtualMirror(source: CGDirectDisplayID) async {
        guard let saved = associations[Self.identity(of: source)],
              let uuid = CFUUIDCreateFromString(nil, saved.targetUUID as CFString) else { return }
        let target = CGDisplayGetDisplayIDFromUUID(uuid)
        guard target != kCGNullDirectDisplay, CGDisplayIsOnline(target) != 0 else { return }
        let origin = CGPoint(x: Int(saved.x), y: Int(saved.y))
        // Replaying a saved layout must not overwrite it with an intermediate
        // arrangement while the remaining virtual displays are still registering.
        if !(await enableMirror(source: source, target: target, origin: origin, remember: false)) {
            Self.log.error("Could not restore virtual mirror source \(source) to display \(target)")
        }
    }

    /// Retained virtual desktops normally keep their mirror through display sleep.
    /// Only repair a missing relationship or a profile that actually changed.
    func recoverVirtualMirror(source: CGDirectDisplayID) async -> Bool {
        guard !Task.isCancelled, CGDisplayIsOnline(source) != 0,
              let saved = associations[Self.identity(of: source)],
              let target = associatedDisplay(for: Self.identity(of: source)) else { return false }
        let currentSource = CGDisplayMirrorsDisplay(target)
        guard currentSource == kCGNullDirectDisplay || currentSource == source else { return false }
        if currentSource == source,
           ColorProfileService.shared.virtualMirrorProfilesMatch(source: source, target: target) {
            Self.log.notice("Retained virtual mirror source \(source) to display \(target) after resume")
            return true
        }
        guard !Task.isCancelled else { return false }
        let origin = currentSource == source ? CGDisplayBounds(source).origin : CGPoint(x: Int(saved.x), y: Int(saved.y))
        let success = await enableMirror(source: source, target: target, origin: origin, remember: false)
        let verified = success && CGDisplayMirrorsDisplay(target) == source
        if verified {
            Self.log.notice("Restored virtual mirror source \(source) to display \(target) after resume")
        } else if !Task.isCancelled {
            Self.log.error("Could not restore virtual mirror source \(source) to display \(target) after resume")
        }
        return verified
    }

    func hasSavedAssociation(for identity: String) -> Bool {
        associations[identity] != nil
    }

    func associatedDisplay(for identity: String) -> CGDirectDisplayID? {
        guard let saved = associations[identity],
              let uuid = CFUUIDCreateFromString(nil, saved.targetUUID as CFString) else { return nil }
        let target = CGDisplayGetDisplayIDFromUUID(uuid)
        return target != kCGNullDirectDisplay && CGDisplayIsOnline(target) != 0 ? target : nil
    }

    func forgetVirtualMirror(identity: String) {
        var saved = associations
        saved.removeValue(forKey: identity)
        associations = saved
    }

    private static func identity(of displayID: CGDirectDisplayID) -> String {
        CrispVirtualDisplayIdentity.uuid(productID: CGDisplayModelNumber(displayID), serialNumber: CGDisplaySerialNumber(displayID))
    }

    // MARK: - Query (source perspective)

    /// Returns true when `displayID` is acting as a mirror source, 
    /// i.e., at least one other online display is cloning it.
    func isMirrorSource(_ displayID: CGDirectDisplayID) -> Bool {
        mirrorTargets(of: displayID) != nil
    }

    /// Returns the first display that is mirroring `sourceID`, or nil if none.
    func mirrorTargets(of sourceID: CGDirectDisplayID) -> CGDirectDisplayID? {
        var count: UInt32 = 0
        CGGetOnlineDisplayList(0, nil, &count)
        guard count > 0 else { return nil }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetOnlineDisplayList(count, &ids, &count)
        return ids.first { $0 != sourceID && CGDisplayMirrorsDisplay($0) == sourceID }
    }

    // MARK: - Disable

    /// Stops `displayID` from mirroring. Same timeout-guarded transaction as enableMirror.
    @discardableResult
    func disableMirror(displayID: CGDirectDisplayID) async -> Bool {
        let source = CGDisplayMirrorsDisplay(displayID)
        let success = await CGHelpers.runWithTimeout(seconds: 10, fallback: false) {
            var config: CGDisplayConfigRef?
            guard CGBeginDisplayConfiguration(&config) == .success,
                  let cfg = config else { return false }
            CGConfigureDisplayMirrorOfDisplay(cfg, displayID, kCGNullDirectDisplay)
            let result = CGCompleteDisplayConfiguration(cfg, .forSession)
            if result != .success {
                CGCancelDisplayConfiguration(cfg)
                return false
            }
            return true
        }
        if success, source != kCGNullDirectDisplay,
           CGDisplayVendorNumber(source) == CrispVirtualDisplayIdentity.vendorID,
           mirrorTargets(of: source) == nil {
            forgetVirtualMirror(identity: Self.identity(of: source))
        }
        return success
    }
}
