import Foundation

/// Owned by the controller on the main actor. Retries carry the same ticket
/// until a newer request, an edit or a deletion supersedes it.
public struct SubscriptionState<Node> {
    private var tickets: [UUID: UUID] = [:]
    private struct Stamp: Equatable {
        let inode: UInt64
        let bytes: UInt64
        let modified: Date

        init?(_ url: URL) {
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
                  let inode = attrs[.systemFileNumber] as? NSNumber,
                  let bytes = attrs[.size] as? NSNumber,
                  let date = attrs[.modificationDate] as? Date else { return nil }
            self.inode = inode.uint64Value
            self.bytes = bytes.uint64Value
            self.modified = date
        }
    }
    private var cache: [UUID: (Stamp, [Node])] = [:]
    private var recency: [UUID] = []
    private var cachedBytes: UInt64 = 0
    private let byteLimit: UInt64

    /// The byte limit is measured in serialized file bytes, not estimated Swift heap size.
    public init(byteLimit: UInt64 = 8 * 1024 * 1024) { self.byteLimit = byteLimit }

    private mutating func evict(_ id: UUID) {
        if let removed = cache.removeValue(forKey: id) { cachedBytes -= removed.0.bytes }
        recency.removeAll { $0 == id }
    }

    public mutating func begin(_ id: UUID) -> UUID {
        let token = UUID()
        tickets[id] = token
        return token
    }

    public func accepts(_ id: UUID, _ token: UUID) -> Bool {
        tickets[id] == token
    }

    public mutating func invalidate(_ id: UUID) {
        tickets[id] = nil
        evict(id)
    }

    public mutating func nodes(_ id: UUID, file: URL, read: () -> [Node]) -> [Node] {
        guard let stamp = Stamp(file) else {
            evict(id)
            return read()
        }
        if let (prior, nodes) = cache[id], prior == stamp {
            if recency.last != id {
                recency.removeAll { $0 == id }
                recency.append(id)
            }
            return nodes
        }
        let nodes = read()
        evict(id)
        if !nodes.isEmpty, stamp.bytes <= byteLimit, Stamp(file) == stamp {
            while cache.count >= 16 || cachedBytes > byteLimit - stamp.bytes {
                guard let old = recency.first else { break }
                evict(old)
            }
            cache[id] = (stamp, nodes)
            recency.append(id)
            cachedBytes += stamp.bytes
        }
        return nodes
    }

    public static func affectsConnection(_ id: UUID, selected: UUID?, backup: UUID?, merged: Bool) -> Bool {
        merged || id == selected || id == backup
    }
}

public enum GroupHealth: Equatable {
    case unknown, reachable, unreachable

    /// sing-box omits failed members. A valid empty object means none replied.
    /// A failed request or malformed response must never be treated as an empty object.
    public init(_ delays: [String: Int]?) {
        guard let delays, delays.values.allSatisfy({ $0 >= 0 }) else { self = .unknown; return }
        self = delays.values.contains(where: { $0 > 0 }) ? .reachable : .unreachable
    }

    public static func shouldSwitch(first: Self, confirmation: Self, backup: Self) -> Bool {
        first == .unreachable && confirmation == .unreachable && backup == .reachable
    }
}
