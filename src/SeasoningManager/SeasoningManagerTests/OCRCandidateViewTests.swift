import Testing
import UIKit

@testable import SeasoningManager

@MainActor
struct OCRCandidateViewTests {
    @Test func requiresAnExplicitChoiceAndPreservesOriginalText() throws {
        let line = try source("　しょうゆ  ", y: 0.75)
        let review = OCRCandidateReview(image: UIImage(), productNames: [line])

        #expect(review.selection(for: nil) == nil)
        let choice = try #require(review.candidates.first)
        #expect(review.selection(for: choice.id)?.confirmation == .productName(line))
    }

    @Test func distinguishesIdenticalPrintsAndDoesNotConfirmManufacturingDate() throws {
        let upper = try source("2026/09/28", y: 0.75)
        let lower = try source(upper.text, y: 0.125)
        let date = Date(timeIntervalSince1970: 1_790_553_600)
        let bestBefore = ExpirationCandidate(date: .candidate(date, source: upper), labels: [])
        let label = PrintedDateLabel(kind: .manufactured, source: try source("製造日", y: 0.25))
        let manufactured = ExpirationCandidate(date: .needsConfirmation(lower), labels: [label])
        let review = OCRCandidateReview(image: UIImage(), expirations: [bestBefore, manufactured])

        let first = try #require(review.candidates.first)
        let last = try #require(review.candidates.last)
        #expect(review.selection(for: first.id)?.confirmation == .expiration(date, source: upper))
        let selected = try #require(review.selection(for: last.id))
        #expect(selected.source == lower)
        #expect(selected.labels == "製造日")
        #expect(selected.confirmation == nil)
    }

    @Test func outlinesOnlyTheSelectedLineWhenPrintsAreClose() throws {
        // 画像高が200ptなら上の行は76〜80pt、下の行は81〜85ptで、間隔は1pt。
        let upper = try source("しょうゆ", y: 0.6, height: 0.02)
        let lower = try source("うすくち", y: 0.575, height: 0.02)
        let review = OCRCandidateReview(image: UIImage(), productNames: [upper, lower])
        let first = try #require(review.candidates.first)
        let last = try #require(review.candidates.last)

        #expect(review.outlinedCandidates(selectedID: nil).map(\.source) == [upper, lower])
        #expect(review.outlinedCandidates(selectedID: first.id).map(\.source) == [upper])
        #expect(review.outlinedCandidates(selectedID: last.id).map(\.source) == [lower])
    }

    @Test func newImageCannotInheritASelectionEvenWithIdenticalTextAndPosition() throws {
        let line = try source("ごま油", y: 0.125)
        let original = OCRCandidateReview(image: UIImage(), productNames: [line])
        let oldID = try #require(original.candidates.first?.id)

        let next = OCRCandidateReview(image: UIImage(), productNames: [line])
        let empty = OCRCandidateReview(image: UIImage(), productNames: [])
        #expect(next.selection(for: oldID) == nil)
        #expect(empty.selection(for: oldID) == nil)
    }

    @Test(arguments: [
        (0.125, 0.75, 25.0, 10.0, "上段・左"),
        (0.75, 0.75, 150.0, 10.0, "上段・右"),
        (0.375, 0.5, 75.0, 30.0, "中段・中央"),
        (0.75, 0.125, 150.0, 60.0, "下段・右"),
    ])
    func mapsVisionCoordinatesToTheDisplayedImage(
        _ sample: (x: Double, y: Double, left: Double, top: Double, position: String)
    ) throws {
        let line = try source("みそ", x: sample.x, y: sample.y)
        let review = OCRCandidateReview(image: UIImage(), productNames: [line])
        let choice = try #require(review.candidates.first)

        let frame = choice.frame(in: CGSize(width: 200, height: 80))
        #expect(frame == CGRect(x: sample.left, y: sample.top, width: 50, height: 10))
        #expect(choice.position == sample.position)
    }

    private func source(
        _ text: String, x: CGFloat = 0.125, y: CGFloat, height: CGFloat = 0.125
    ) throws -> RecognizedTextLine {
        let box = CGRect(x: x, y: y, width: 0.25, height: height)
        return try #require(RecognizedTextLine(text: text, boundingBox: box))
    }
}
