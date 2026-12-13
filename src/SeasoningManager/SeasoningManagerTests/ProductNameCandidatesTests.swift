import CoreGraphics
import Testing

@testable import SeasoningManager

struct ProductNameCandidatesTests {
    @Test func noRecognizedLinesYieldsNoCandidates() {
        #expect(ProductNameCandidates.extract(from: []).isEmpty)
    }

    @Test(arguments: [
        ["北の蔵", "丸大豆しょうゆ", "500 mL", "香り豊か"],
        ["だし しょうゆ", "だししょうゆ"],
    ])
    func keepsDistinctLinesInRecognitionOrder(_ texts: [String]) throws {
        let lines = try texts.map { text in
            try #require(RecognizedTextLine(text: text, boundingBox: .zero))
        }

        #expect(ProductNameCandidates.extract(from: lines) == lines)
    }

    @Test(arguments: ["　みりん ", "みりん", "\tみりん\n"])
    func keepsFirstTextAndPositionForRepeatedLines(_ repeatedText: String) throws {
        let top = CGRect(x: 0.2, y: 0.8, width: 0.6, height: 0.1)
        let bottom = CGRect(x: 0.3, y: 0.1, width: 0.4, height: 0.1)
        let first = try #require(RecognizedTextLine(text: "　みりん ", boundingBox: top))
        let other = try #require(RecognizedTextLine(text: "本醸造", boundingBox: .zero))
        let repeated = try #require(RecognizedTextLine(text: repeatedText, boundingBox: bottom))

        let candidates = ProductNameCandidates.extract(from: [first, other, repeated])

        #expect(candidates == [first, other])
    }
}
