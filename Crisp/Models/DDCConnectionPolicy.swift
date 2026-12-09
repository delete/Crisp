import CoreGraphics

/// Pure access checks shared by queued DDC work and connection-time probes. No IOKit calls.
struct DDCConnectionPolicy {
    struct Connection: Equatable {
        let uuid: String
        let fingerprint: String
    }

    struct Operation: Equatable, Sendable {
        let displayID: CGDirectDisplayID
        let uuid: String
        let generation: DDCOperationGeneration.Token
    }

    let disabledForLaunch: Bool
    private(set) var disabledUUIDs: Set<String>
    private var connections: [CGDirectDisplayID: Connection] = [:]
    private var generations = DDCOperationGeneration()

    init(disabledUUIDs: Set<String> = [], disabledForLaunch: Bool = false) {
        self.disabledUUIDs = disabledUUIDs
        self.disabledForLaunch = disabledForLaunch
    }

    mutating func updateConnections(_ current: [CGDirectDisplayID: Connection]) {
        let allIDs = Set(connections.keys).union(current.keys)
        for id in allIDs where connections[id] != current[id] {
            generations.invalidate(displayID: id)
        }
        connections = current
    }

    mutating func setDisabled(_ disabled: Bool, for uuid: String) {
        guard disabledUUIDs.contains(uuid) != disabled else { return }
        if disabled {
            disabledUUIDs.insert(uuid)
        } else {
            disabledUUIDs.remove(uuid)
        }
        for (id, connection) in connections where connection.uuid == uuid {
            generations.invalidate(displayID: id)
        }
    }

    func operation(for displayID: CGDirectDisplayID) -> Operation? {
        guard !disabledForLaunch, let connection = connections[displayID],
              !disabledUUIDs.contains(connection.uuid) else { return nil }
        return Operation(displayID: displayID, uuid: connection.uuid,
                         generation: generations.currentToken(for: displayID))
    }

    func hasConnection(for displayID: CGDirectDisplayID) -> Bool {
        connections[displayID] != nil
    }

    func allows(_ operation: Operation) -> Bool {
        self.operation(for: operation.displayID) == operation
    }
}
