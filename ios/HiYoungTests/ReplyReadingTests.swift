import XCTest
@testable import WanDot

final class ReplyReadingTests: XCTestCase {
    func testNumericColumnsIncludeSignedValuesButNotProseStartingWithDigits() {
        let rows: [[AttributedString]] = [["第 1 项", "-2,000.50", "12 人参会"], ["第 2 项", "+3%", "5 人请假"]]
        XCTAssertTrue(ReplyReading.isNumericColumn(rows, column: 1))
        XCTAssertFalse(ReplyReading.isNumericColumn(rows, column: 2))
        XCTAssertFalse(ReplyReading.isNumericColumn(rows, column: 3))
    }

    func testOrdinaryTextAndCodeDoNotInventActionsOrSources() {
        let reading = ReplyReading(blocks: MarkdownParser.parse("早上好。\n\n```\n| A | B |\n| --- | --- |\n| 1 | 2 |\n```"))
        XCTAssertTrue(reading.checks.isEmpty)
        XCTAssertTrue(reading.sources.isEmpty)
    }

    func testLinksAreDeduplicatedAndQuotedRowsKeepTheirColumns() throws {
        let source = "[报告](https://example.com/report) [重复](https://example.com/report) [不可信](file:///tmp/test)\n\n| 指标 | 描述 | 结果 |\n|---|---|---|\n| 利润 | | 3% |\n| 收入 | **平台** | 5% |"
        let blocks = MarkdownParser.parse(source)
        let reading = ReplyReading(blocks: blocks)
        XCTAssertEqual(reading.sources.map(\.title), ["报告"])
        XCTAssertEqual(reading.checks, ["利润 · 3%", "收入 · 平台 · 5%"])
        guard case .table(_, let header, let rows) = blocks.last else { return XCTFail("table") }
        let row = ReplyTableRow(index: 0, header: header, row: rows[0])
        XCTAssertEqual(row.excerpt, "指标 · 利润\n结果 · 3%")
    }

    func testReviewChoicesAreLocalFutureDatesEvenOnSunday() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Shanghai"))
        let date = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 19)))
        let times = ReplyReading.reviewDates(now: date, calendar: calendar)
        XCTAssertEqual(times.count, 3)
        XCTAssertEqual(Set(times).count, 3)
        XCTAssertTrue(times.allSatisfy { $0 > date })
        XCTAssertEqual(times, times.sorted())
    }
}
