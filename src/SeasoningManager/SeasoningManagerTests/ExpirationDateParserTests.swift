import CoreGraphics
import Foundation
import Testing

@testable import SeasoningManager

struct ExpirationDateParserTests {
    @Test(
        arguments: [
            ("2026.09.28", 2026, 9, 28),
            ("2026/09/28", 2026, 9, 28),
            ("2026年9月28日", 2026, 9, 28),
            ("　2026年12月3日\n", 2026, 12, 3),
            ("2000年02月29日", 2000, 2, 29),
            ("1582.10.15", 1582, 10, 15),
            ("9999/12/31", 9999, 12, 31),
        ],
        ["Asia/Tokyo", "America/Los_Angeles"]
    )
    func preservesPrintedDayAndSource(
        _ input: (text: String, year: Int, month: Int, day: Int), _ zone: String
    ) throws {
        let line = try recognizedLine(input.text)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: zone))
        let expected = DateComponents(year: input.year, month: input.month, day: input.day)
        let date = try #require(calendar.date(from: expected))

        let result = ExpirationDateParser.parse(line, timeZone: calendar.timeZone)

        #expect(result == .candidate(date, source: line))
    }

    @Test(arguments: [
        "26.09.28", "2026/09", "2026年9月", "2026.09.2?", "2026/9/28", "2026.09/28",
        "2026年9月28", "2026.09.28 2026.10.01", "製造日 2026/09/28", "２０２６/09/28",
        "0000.01.01", "2026/00/01", "2026/13/01", "2026年1月0日", "2026.04.31", "　2026/02/29\n",
        "1500.02.29", "1582.10.04", "1582.10.14", "10000/01/01",
    ])
    func keepsAmbiguousOrInvalidLineForConfirmation(_ text: String) throws {
        let line = try recognizedLine(text)
        let timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))

        let result = ExpirationDateParser.parse(line, timeZone: timeZone)

        #expect(result == .needsConfirmation(line))
    }

    private func recognizedLine(_ text: String) throws -> RecognizedTextLine {
        let box = CGRect(x: 0.1, y: 0.4, width: 0.5, height: 0.2)
        return try #require(RecognizedTextLine(text: text, boundingBox: box))
    }
}
