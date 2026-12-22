import XCTest
import KongPrismCore

final class RestartBudgetTests: XCTestCase {
    func testBurstStopsAtThreeAndGraduallyRecovers() {
        var budget = RestartBudget()
        XCTAssertEqual(budget.next(at: 0), 1)
        XCTAssertEqual(budget.next(at: 30), 2)
        XCTAssertEqual(budget.next(at: 60), 3)
        XCTAssertNil(budget.next(at: 599))
        XCTAssertEqual(budget.next(at: 600), 3)
        XCTAssertNil(budget.next(at: 601))
        XCTAssertEqual(budget.next(at: 1200), 1)
    }

    func testIsolatedFailuresAcrossThirtyDays() {
        var budget = RestartBudget()
        for hour in 0..<(30 * 24) {
            XCTAssertEqual(budget.next(at: Double(hour) * 3600), 1)
        }
    }

    func testExplicitReconnectStartsWithFreshBudget() {
        var budget = RestartBudget()
        for _ in 0..<3 { _ = budget.next(at: 0) }
        XCTAssertNil(budget.next(at: 1))
        budget = RestartBudget()
        XCTAssertEqual(budget.next(at: 2), 1)
    }
}
