import XCTest
import KongPrismCore

final class DiagnosticSummaryTests: XCTestCase {
    typealias Finding = DiagnosticFinding

    func testStoppedIsInformationalButUnexpectedExitIsNot() {
        XCTAssertNil(Finding.engine(running: false, expected: false))
        XCTAssertEqual(Finding.engine(running: false, expected: true), false)
        XCTAssertEqual(Finding.engine(running: true, expected: true), true)
    }

    func testSummarySeparatesNotesAndErrors() {
        let text = Finding.summary([Finding(.nodes, false), Finding(.nodes, nil), Finding(.nodes, true)])
        XCTAssertEqual(text, "KongPrism · 诊断摘要\n共 3 项，需关注 1 项\n节点选择与测速 · 需关注 1，通过 1，说明 1")
    }

    func testAdvicePrioritizesUnderlyingNetwork() {
        let rows = [Finding(.sites, false), Finding(.nodes, false), Finding(.network, false)]
        XCTAssertEqual(Finding.advice(rows), Finding.advice([Finding(.network, false)]))
        XCTAssertNil(Finding.advice([Finding(.engine, nil), Finding(.nodes, true)]))
    }

    func testStableOrderingAcrossCheckCompletionOrder() {
        let rows = Finding.Check.allCases.map { Finding($0, true) }
        XCTAssertEqual(Finding.summary(rows), Finding.summary(Array(rows.reversed())))
    }
}
