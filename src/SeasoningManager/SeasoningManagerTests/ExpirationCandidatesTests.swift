import CoreGraphics
import Foundation
import Testing

@testable import SeasoningManager

struct ExpirationCandidatesTests {
    @Test func prioritizesBestBeforeAndKeepsEachOriginalLine() throws {
        let manufactured = try line("製造日 2026/08/20", x: 0.1, y: 0.8)
        let bestBefore = try line("　賞味期限： 2026年9月28日 ", x: 0.1, y: 0.6)
        let repeated = try line(bestBefore.text, x: 0.1, y: 0.4)
        let unknown = try line("2026/09/28", x: 0.1, y: 0.2)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let date = try #require(calendar.date(from: DateComponents(year: 2026, month: 9, day: 28)))

        let candidates = ExpirationCandidates.extract(
            from: [manufactured, bestBefore, unknown, repeated], timeZone: calendar.timeZone
        )

        #expect(
            candidates.map(\.date) == [
                .candidate(date, source: bestBefore),
                .candidate(date, source: repeated),
                .needsConfirmation(manufactured),
                .needsConfirmation(unknown),
            ]
        )
        #expect(candidates.first?.labels == [PrintedDateLabel(kind: .bestBefore, source: bestBefore)])
    }

    @Test(arguments: [
        ("製造日", PrintedDateLabel.Kind.manufactured),
        ("消費期限", PrintedDateLabel.Kind.useBy),
        ("開封後", PrintedDateLabel.Kind.afterOpening),
    ])
    func neverPromotesOtherDates(_ input: (text: String, kind: PrintedDateLabel.Kind)) throws {
        let inline = try line("\(input.text)：2026.09.28", x: 0.1, y: 0.8)
        let label = try line(input.text, x: 0.1, y: 0.4)
        let date = try line("2026.09.28", x: 0.32, y: 0.4)

        let candidates = ExpirationCandidates.extract(from: [date, inline, label], timeZone: .gmt)

        #expect(candidates.map(\.date) == [.needsConfirmation(date), .needsConfirmation(inline)])
        #expect(
            candidates.map(\.labels) == [
                [PrintedDateLabel(kind: input.kind, source: label)],
                [PrintedDateLabel(kind: input.kind, source: inline)],
            ]
        )
    }

    @Test(arguments: [(0.32, 0.8), (0.1, 0.72), (0.1, 0.7)])
    func associatesTheLabelOnTheLeftOrAbove(_ position: (x: Double, y: Double)) throws {
        let label = try line(" 賞味期限： ", x: 0.1, y: 0.8)
        let date = try line(" 2026/09/28 ", x: position.x, y: position.y)
        let other = try line("2026/08/01", x: 0.65, y: 0.2)

        let candidates = ExpirationCandidates.extract(from: [other, date, label], timeZone: .gmt)

        let expected = Date(timeIntervalSince1970: 1_790_553_600)  // 2026-09-28 00:00 UTC
        #expect(candidates.map(\.date) == [.candidate(expected, source: date), .needsConfirmation(other)])
        #expect(candidates.first?.labels == [PrintedDateLabel(kind: .bestBefore, source: label)])
    }

    @Test(arguments: [(0.1, 0.68), (0.1, 0.499), (0.4, 0.6), (0.32, 0.52)])
    func rejectsAboveDistantOrDiagonalDates(_ position: (x: Double, y: Double)) throws {
        let label = try line("賞味期限", x: 0.1, y: 0.6)
        let date = try line("2026/09/28", x: position.x, y: position.y)

        let candidates = ExpirationCandidates.extract(from: [label, date], timeZone: .gmt)

        #expect(candidates.map(\.date) == [.needsConfirmation(date)])
    }

    @Test func doesNotGuessBetweenConflictingLabels() throws {
        let left = try line("賞味期限", x: 0.1, y: 0.5)
        let above = try line("製造日", x: 0.32, y: 0.58)
        let date = try line("2026/09/28", x: 0.32, y: 0.5)

        let candidates = ExpirationCandidates.extract(from: [left, date, above], timeZone: .gmt)

        #expect(candidates.map(\.date) == [.needsConfirmation(date)])
        #expect(candidates.first?.labels.map(\.source) == [left, above])
    }

    @Test func excludesInlineManufacturingDateFromDistanceComparison() throws {
        let label = try line("賞味期限", x: 0.1, y: 0.6)
        let right = try line("2026/09/28", x: 0.32, y: 0.6)
        let below = try line("製造日 2026/08/10", x: 0.1, y: 0.55)

        let candidates = ExpirationCandidates.extract(from: [below, label, right], timeZone: .gmt)

        let expected = Date(timeIntervalSince1970: 1_790_553_600)  // 2026-09-28 00:00 UTC
        #expect(candidates.map(\.date) == [.candidate(expected, source: right), .needsConfirmation(below)])
        #expect(candidates.first?.labels == [PrintedDateLabel(kind: .bestBefore, source: label)])
    }

    @Test func prioritizesOnlyTheNearestDate() throws {
        let label = try line("賞味期限", x: 0.1, y: 0.6)
        let farther = try line("2026/09/29", x: 0.1, y: 0.51)
        let nearer = try line("2026/09/28", x: 0.32, y: 0.6)

        let candidates = ExpirationCandidates.extract(from: [farther, nearer, label], timeZone: .gmt)

        let expected = Date(timeIntervalSince1970: 1_790_553_600)  // 2026-09-28 00:00 UTC
        #expect(candidates.map(\.date) == [.candidate(expected, source: nearer), .needsConfirmation(farther)])
    }

    @Test func doesNotChooseBetweenEquidistantDates() throws {
        let label = try line("賞味期限", x: 0.1, y: 0.6)
        let right = try line("2026/09/28", x: 0.32, y: 0.6)
        let below = try line("2026/09/29", x: 0.1, y: 0.53)

        let candidates = ExpirationCandidates.extract(from: [label, right, below], timeZone: .gmt)

        #expect(candidates.map(\.date) == [.needsConfirmation(right), .needsConfirmation(below)])
    }

    @Test(arguments: [
        "202O.09.28", "2026年□月28日", "2026/□9/28", "2026年×月28日", "2026年□月□日",
        "26.09.28", "2026年9月", "2026.09.2?", "2026/02/29", "2026/09/28 2026/10/01", "開封後 2026/09/28",
    ])
    func keepsUncertainPrintsForConfirmation(_ text: String) throws {
        let original = try line("賞味期限 \(text)", x: 0.1, y: 0.8)

        let candidates = ExpirationCandidates.extract(from: [original], timeZone: .gmt)

        #expect(candidates.map(\.date) == [.needsConfirmation(original)])
    }

    @Test func ignoresPhoneNumberButKeepsTheWholeLineWithADate() throws {
        let phone = try line("お問い合わせ 0120-12-3456", x: 0.1, y: 0.8)
        let mixed = try line("賞味期限 2026/09/28 お問い合わせ 0120-12-3456", x: 0.1, y: 0.6)

        let candidates = ExpirationCandidates.extract(from: [phone, mixed], timeZone: .gmt)

        #expect(candidates.map(\.date) == [.needsConfirmation(mixed)])
    }

    @Test func ignoresLabelsAndUnrelatedTextWithoutDates() throws {
        let lines = try ["賞味期限", "しょうゆ", "500 mL", "食塩相当量 12.5g / 100g"].map {
            try line($0, x: 0.1, y: 0.6)
        }

        #expect(ExpirationCandidates.extract(from: lines, timeZone: .gmt).isEmpty)
        #expect(ExpirationCandidates.extract(from: [], timeZone: .gmt).isEmpty)
    }

    private func line(_ text: String, x: CGFloat, y: CGFloat) throws -> RecognizedTextLine {
        let box = CGRect(x: x, y: y, width: 0.2, height: 0.05)
        return try #require(RecognizedTextLine(text: text, boundingBox: box))
    }
}
