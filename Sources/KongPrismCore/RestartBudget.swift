import Foundation

/// Count unexpected exits in a rolling ten-minute window. Normal operation
/// between isolated crashes naturally replenishes the budget without a timer.
public struct RestartBudget {
    private var exits: [TimeInterval] = []
    public init() {}
    public mutating func next(at uptime: TimeInterval) -> Int? {
        exits.removeAll { uptime - $0 >= 600 }
        guard exits.count < 3 else { return nil }
        exits.append(uptime)
        return exits.count
    }
}
