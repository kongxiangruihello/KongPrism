import XCTest
import KongPrismCore

final class RuntimeStateTests: XCTestCase {
    func testColdStartAndRepeatedEventsAreSilent() {
        var events = NetworkTransitions()
        XCTAssertNil(events.observe(online: true, transport: "wifi", router: "A"))
        for _ in 0..<1000 {
            XCTAssertNil(events.observe(online: true, transport: "wifi", router: "A"))
        }
        XCTAssertNil(events.observe(online: true, transport: nil, router: nil))
        XCTAssertNil(events.observe(online: true, transport: "wifi", router: "A"))
        XCTAssertEqual(events.observe(online: true, transport: "wifi", router: "B"), .switched)
        XCTAssertEqual(events.observe(online: true, transport: "wired", router: "B"), .switched)
    }

    func testOfflineLaunchAndRecovery() {
        var events = NetworkTransitions()
        XCTAssertNil(events.observe(online: false, transport: nil, router: nil))
        XCTAssertEqual(events.observe(online: true, transport: nil, router: nil), .restored)
        XCTAssertNil(events.observe(online: true, transport: "wifi", router: "A"))
        XCTAssertEqual(events.observe(online: false, transport: nil, router: nil), .offline)
        XCTAssertNil(events.observe(online: false, transport: nil, router: nil))
        XCTAssertEqual(events.observe(online: true, transport: "wired", router: "B"), .restored)
    }

    func testCounterDecodeSkipsLargeConnectionList() throws {
        let list = Array(repeating: #"{"id":"abc","metadata":{"host":"test"}}"#, count: 5000).joined(separator: ",")
        let data = Data("{\"connections\":[\(list)],\"uploadTotal\":4294967297,\"downloadTotal\":99}".utf8)
        let result = try JSONDecoder().decode(TrafficTotals.self, from: data)
        XCTAssertEqual(result.upload, 4294967297)
        XCTAssertEqual(result.download, 99)
        XCTAssertThrowsError(try JSONDecoder().decode(TrafficTotals.self, from: Data("{}".utf8)))
    }

    @MainActor func testConcurrentReadAndSessionInvalidation() async {
        let read = SharedRead<Int>()
        var resume: CheckedContinuation<Void, Never>?
        let first = Task { await read.read {
            await withCheckedContinuation { resume = $0 }
            return 10
        } }
        while resume == nil { await Task.yield() }
        var joined = false
        let second = Task { @MainActor in
            joined = true
            return await read.read { XCTFail("duplicate work"); return 20 }
        }
        while !joined { await Task.yield() }
        read.invalidate()
        let fresh = await read.read { 30 }
        resume?.resume()
        let a = await first.value
        let b = await second.value
        XCTAssertNil(a)
        XCTAssertNil(b)
        XCTAssertEqual(fresh, 30)
    }

    func testByteLimitAndLRU() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let ids = [UUID(), UUID(), UUID(), UUID()]
        let urls = ids.map { dir.appendingPathComponent($0.uuidString) }
        for i in ids.indices { try Data(count: i == 3 ? 10 : 4).write(to: urls[i]) }
        var cache = SubscriptionState<Int>(byteLimit: 8)
        var reads = [0, 0, 0, 0]
        for i in [0, 1, 0, 2, 0, 1, 3, 3] {
            _ = cache.nodes(ids[i], file: urls[i]) { reads[i] += 1; return [i] }
        }
        XCTAssertEqual(reads, [1, 2, 1, 2])
    }
}
