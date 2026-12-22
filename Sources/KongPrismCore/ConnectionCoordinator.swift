/// Serializes lifecycle operations, including non-cancellable subprocess work.
/// A replacement invalidates the old task immediately but never overtakes it.
@MainActor
public final class ConnectionCoordinator {
    private var tail: Task<Void, Never>?
    public private(set) var isClosing = false

    public init() {}

    public func replace(_ operation: @escaping @MainActor () async -> Void) {
        guard !isClosing else { return }
        let previous = tail
        previous?.cancel()
        tail = Task { @MainActor in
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
