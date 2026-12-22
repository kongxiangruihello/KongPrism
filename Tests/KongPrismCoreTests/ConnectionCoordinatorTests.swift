import XCTest
import KongPrismCore

final class ConnectionCoordinatorTests: XCTestCase {
    @MainActor func testBurstKeepsLastIntent() async {
        let queue = ConnectionCoordinator()
        var ran = [Int]()
        for i in 0..<20 { queue.replace { ran.append(i) } }
        await queue.drain()
        XCTAssertEqual(ran, [19])
        XCTAssertFalse(queue.isBusy)
    }

    @MainActor func testDisconnectWaitsForUninterruptibleStart() async {
        let queue = ConnectionCoordinator()
        var events = [String]()
        var release: CheckedContinuation<Void, Never>?
        queue.replace {
            await withCheckedContinuation { release = $0 }
            events.append("started")
            if !Task.isCancelled { events.append("enabled") }
        }
        while release == nil { await Task.yield() }
        XCTAssertTrue(queue.isBusy)
        queue.replace { events.append("stopped") }
        await Task.yield()
        XCTAssertTrue(events.isEmpty)
        release?.resume()
        await queue.drain()
        XCTAssertEqual(events, ["started", "stopped"])
    }

    @MainActor func testCancelRecoveryDuringBackoff() async {
        let queue = ConnectionCoordinator()
        var waiting = false
        var restarted = false
        queue.replace {
            waiting = true
            do { try await Task.sleep(nanoseconds: 2_000_000_000) } catch { return }
            restarted = true
        }
        while !waiting { await Task.yield() }
        queue.replace {}
        await queue.drain()
        XCTAssertFalse(restarted)
    }

    @MainActor func testShutdownRejectsLateWork() async {
        let queue = ConnectionCoordinator()
        await queue.close()
        queue.replace { XCTFail("start after shutdown") }
        await queue.drain()
    }
}
