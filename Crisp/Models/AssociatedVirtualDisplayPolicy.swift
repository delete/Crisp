enum AssociatedVirtualDisplayPolicy {
    enum Action: Equatable { case none, suspend, resume, restore }

    static func action(hasAssociation: Bool, isActive: Bool, targetOnline: Bool,
                       isPaused: Bool, wasDisconnected: Bool, hasOtherActiveDisplay: Bool) -> Action {
        guard hasAssociation else { return .none }
        if !targetOnline {
            return isActive && hasOtherActiveDisplay ? .suspend : .none
        }
        if !isActive && isPaused { return .resume }
        if isActive && wasDisconnected { return .restore }
        return .none
    }
}
