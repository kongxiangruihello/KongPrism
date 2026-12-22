import Foundation

/// Decode only cumulative counters, even when the connection list has thousands of rows.
public struct TrafficTotals: Decodable, Equatable, Sendable {
    public let upload: Int64
    public let download: Int64
    enum CodingKeys: String, CodingKey {
        case upload = "uploadTotal"
        case download = "downloadTotal"
    }
}

/// Share overlapping reads. Invalidating a session revokes its result even when
/// the underlying operation ignores cancellation.
@MainActor
public final class SharedRead<Value> {
    private var pending: Task<Value?, Never>?
    private var generation = 0
    public init() {}

    public func invalidate() {
        generation &+= 1
        pending?.cancel()
        pending = nil
    }

    public func read(_ operation: @escaping @MainActor () async -> Value?) async -> Value? {
        let epoch = generation
        let task: Task<Value?, Never>
        if let pending {
            task = pending
        } else {
            task = Task { @MainActor in
                guard !Task.isCancelled else { return nil }
                let value = await operation()
                if generation == epoch { pending = nil }
                return value
            }
            pending = task
        }
        let result = await task.value
        return generation == epoch && !Task.isCancelled ? result : nil
    }
}

public struct NetworkTransitions {
    public enum Change: Equatable { case offline, restored, switched }
    private var online: Bool?
    private var transport: String?
    private var router: String?
    public init() {}

    /// Absence of an ARP entry is not evidence of an outage.
    public mutating func observe(online next: Bool, transport link: String?, router id: String?) -> Change? {
        defer {
            if !next || online != next { transport = nil; router = nil }
            online = next
            if next {
                if let link { transport = link }
                if let id { router = id }
            }
        }
        guard let before = online else { return nil }
        if next != before { return next ? .restored : .offline }
        guard next else { return nil }
        if let link, let transport, link != transport { return .switched }
        if let id, let router, id != router { return .switched }
        return nil
    }
}
