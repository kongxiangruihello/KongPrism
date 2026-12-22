/// Serializes lifecycle operations, including non-cancellable subprocess work.
/// A replacement invalidates the old task immediately but never overtakes it.
@MainActor
public final class ConnectionCoordinator {
    private var tail: Task<Void, Never>?
    private var generation: UInt64 = 0
    public var isBusy: Bool { tail != nil }
    public private(set) var isClosing = false

    public init() {}

    public func replace(_ operation: @escaping @MainActor () async -> Void) {
        guard !isClosing else { return }
        generation &+= 1
        let current = generation
        let previous = tail
        previous?.cancel()
        tail = Task { @MainActor in
            defer { if generation == current { tail = nil } }
            await previous?.value
            guard !Task.isCancelled else { return }
            await operation()
        }
    }

    public func drain() async {
        await tail?.value
    }

    public func close() async {
        isClosing = true
        tail?.cancel()
        await drain()
    }
}
