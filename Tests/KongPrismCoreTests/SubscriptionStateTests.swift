import XCTest
import KongPrismCore

final class SubscriptionStateTests: XCTestCase {
    typealias State = SubscriptionState<String>

    func testNewerRequestInvalidatesOldResponseAndRetry() {
        var state = State()
        let id = UUID(), other = UUID()
        let first = state.begin(id), independent = state.begin(other)
        let latest = state.begin(id)
        XCTAssertFalse(state.accepts(id, first))
        XCTAssertTrue(state.accepts(id, latest))
        XCTAssertTrue(state.accepts(other, independent))
    }

    func testDeleteEditAndReaddCannotReviveOldRequest() {
        var state = State()
        let id = UUID(), old = state.begin(id)
        state.invalidate(id)
        XCTAssertFalse(state.accepts(id, old))
        _ = state.begin(id)
        XCTAssertFalse(state.accepts(id, old))
    }

    func testRemovalFromActiveConfiguration() {
        let id = UUID(), other = UUID()
        XCTAssertTrue(State.affectsConnection(id, selected: other, backup: nil, merged: true))
        XCTAssertTrue(State.affectsConnection(id, selected: other, backup: id, merged: false))
        XCTAssertTrue(State.affectsConnection(id, selected: id, backup: nil, merged: false))
        XCTAssertFalse(State.affectsConnection(id, selected: other, backup: nil, merged: false))
    }

    func testCacheObservesReplacementDeletionAndInvalidation() throws {
        var state = State()
        let id = UUID()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(id.uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("a".utf8).write(to: url, options: .atomic)
        XCTAssertEqual(state.nodes(id, file: url) { ["a"] }, ["a"])
        XCTAssertEqual(state.nodes(id, file: url) { XCTFail("read twice"); return [] }, ["a"])
        try Data("b".utf8).write(to: url, options: .atomic)
        XCTAssertEqual(state.nodes(id, file: url) { ["b"] }, ["b"])
        state.invalidate(id)
        XCTAssertEqual(state.nodes(id, file: url) { ["c"] }, ["c"])
        try FileManager.default.removeItem(at: url)
        XCTAssertTrue(state.nodes(id, file: url) { [] }.isEmpty)
    }

    func testHealthSeparatesErrorsAndNegativeResults() {
        XCTAssertEqual(GroupHealth(nil), .unknown)
        XCTAssertEqual(GroupHealth(["a": -1]), .unknown)
        XCTAssertEqual(GroupHealth([:]), .unreachable)
        XCTAssertEqual(GroupHealth(["a": 0, "b": 22]), .reachable)
    }

    func testFailoverNeedsConfirmationAndLiveBackup() {
        for first in [GroupHealth.unknown, .reachable, .unreachable] {
            for second in [GroupHealth.unknown, .reachable, .unreachable] {
                for backup in [GroupHealth.unknown, .reachable, .unreachable] {
                    XCTAssertEqual(GroupHealth.shouldSwitch(first: first, confirmation: second, backup: backup),
                                   first == .unreachable && second == .unreachable && backup == .reachable)
                }
            }
        }
    }
}
