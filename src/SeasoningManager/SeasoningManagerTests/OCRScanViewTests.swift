import CoreGraphics
import Foundation
import Testing
import UIKit

@testable import SeasoningManager

@MainActor
struct OCRScanViewTests {
    @Test func productNameRequiresConfirmationAndReturnsOriginalTextOnlyOnce() async throws {
        let first = try line(" しょうゆ ")
        let duplicate = try line("しょうゆ")
        var outcomes: [OCRScanFlow.Outcome] = []
        let flow = OCRScanFlow(target: .productName) { outcomes.append($0) }
        let image = UIImage()
        flow.selectImage(image)
        await flow.recognize { input in
            #expect(input === image)
            return .success([first, duplicate])
        }

        let review = try #require(reviewing(flow))
        #expect(review.image === image)
        #expect(review.candidates.map(\.source) == [first])
        flow.handle(.productName(duplicate))
        #expect(outcomes.isEmpty)

        let confirmation = try #require(review.candidates.first?.confirmation)
        flow.handle(confirmation)
        flow.handle(confirmation)
        flow.handle(.cancel)
        #expect(outcomes == [.productName(" しょうゆ ")])
    }

    @Test func expirationUsesRequestedTimeZoneAndRejectsUncertainDates() async throws {
        let timeZone = try #require(TimeZone(secondsFromGMT: 9 * 3600))
        let bestBefore = try line("賞味期限 1970.01.01")
        let ambiguous = try line("賞味期限 26.09.28")
        let date = Date(timeIntervalSince1970: -9 * 3600)
        var outcomes: [OCRScanFlow.Outcome] = []
        let flow = OCRScanFlow(target: .expiration(timeZone: timeZone)) { outcomes.append($0) }
        flow.selectImage(UIImage())
        await flow.recognize { _ in .success([ambiguous, bestBefore]) }

        let review = try #require(reviewing(flow))
        #expect(review.candidates.map(\.source) == [bestBefore, ambiguous])
        #expect(review.candidates.last?.confirmation == nil)
        flow.handle(.expiration(date, source: ambiguous))
        #expect(outcomes.isEmpty)

        let confirmation = try #require(review.candidates.first?.confirmation)
        flow.handle(confirmation)
        #expect(outcomes == [.expiration(date)])
    }

    @Test func emptyReviewAllowsAnotherPhotoWithoutFinishing() async throws {
        let name = try line("ごま油")
        var outcomes: [OCRScanFlow.Outcome] = []
        let flow = OCRScanFlow(target: .productName) { outcomes.append($0) }
        flow.selectImage(UIImage())
        await flow.recognize { _ in .success([]) }
        let empty = try #require(reviewing(flow))
        #expect(empty.candidates.isEmpty)

        flow.handle(.choosePhoto)
        guard case .source(.photoLibrary) = flow.phase else {
            Issue.record("別の写真を選ぶ操作で写真選択へ戻らなかった")
            return
        }
        flow.selectImage(UIImage())
        await flow.recognize { _ in .success([name]) }
        let next = try #require(reviewing(flow))
        #expect(next.candidates.map(\.source) == [name])
        #expect(outcomes.isEmpty)
        flow.handle(.manualInput)
        #expect(outcomes == [.manualInput])
    }

    @Test(arguments: [
        RecognitionFailure.invalidImage, .imageTooLarge, .analysis(NSError(domain: "OCR", code: 1)), .cancelled,
    ])
    func recognitionFailureAllowsRetakingWithoutFinishing(_ failure: RecognitionFailure) async throws {
        let name = try line("みりん")
        var outcomes: [OCRScanFlow.Outcome] = []
        let flow = OCRScanFlow(target: .productName) { outcomes.append($0) }
        flow.selectImage(UIImage())
        await flow.recognize { _ in .failure(failure) }
        guard case .failed = flow.phase else {
            Issue.record("認識失敗を再試行できる状態にしなかった")
            return
        }
        flow.handle(.retake)
        guard case .source(.camera) = flow.phase else {
            Issue.record("再撮影の操作でカメラへ戻らなかった")
            return
        }

        flow.selectImage(UIImage())
        await flow.recognize { _ in .success([name]) }
        let next = try #require(reviewing(flow))
        #expect(outcomes.isEmpty)
        flow.handle(try #require(next.candidates.first?.confirmation))
        #expect(outcomes == [.productName("みりん")])
    }

    @Test(arguments: [Result<[RecognizedTextLine], RecognitionFailure>.success([]), .failure(.cancelled)])
    func cancellationRejectsLateRecognition(_ result: Result<[RecognizedTextLine], RecognitionFailure>) async {
        var outcomes: [OCRScanFlow.Outcome] = []
        let flow = OCRScanFlow(target: .productName) { outcomes.append($0) }
        flow.selectImage(UIImage())
        await flow.recognize { _ in
            flow.handle(.cancel)
            return result
        }

        guard case .finished = flow.phase else {
            Issue.record("キャンセル後に認識結果で画面が変わった")
            return
        }
        #expect(outcomes == [.cancelled])
    }

    @Test(arguments: [Result<[RecognizedTextLine], RecognitionFailure>.success([]), .failure(.cancelled)])
    func dismissedRecognitionTaskCannotShowItsResult(
        _ result: Result<[RecognizedTextLine], RecognitionFailure>
    ) async throws {
        let flow = OCRScanFlow(target: .productName) { _ in Issue.record("画面離脱で値を通知した") }
        flow.selectImage(UIImage())
        let task = Task {
            await flow.recognize { _ in
                withUnsafeCurrentTask { $0?.cancel() }
                return result
            }
        }
        await task.value
        #expect(task.isCancelled)

        let name = try line("ぽん酢")
        await flow.recognize { _ in .success([name]) }
        let next = try #require(reviewing(flow))
        #expect(next.candidates.map(\.source) == [name])
    }

    @Test func manualInputDuringExtractionPreventsLateReview() async throws {
        let date = try line("賞味期限 2026.09.28")
        var outcomes: [OCRScanFlow.Outcome] = []
        let flow = OCRScanFlow(target: .expiration(timeZone: .gmt)) { outcomes.append($0) }
        flow.selectImage(UIImage())
        await flow.recognize(
            extract: { target, lines in
                flow.handle(.manualInput)
                return await target.extract(from: lines)
            },
            using: { _ in .success([date]) }
        )

        guard case .finished = flow.phase else {
            Issue.record("手入力へ戻った後に候補確認が開いた")
            return
        }
        #expect(outcomes == [.manualInput])
    }

    @Test func cancelledExtractionDoesNotReplaceTheNextReview() async throws {
        let previous = try line("みそ")
        let flow = OCRScanFlow(target: .productName) { _ in Issue.record("画面離脱で値を通知した") }
        flow.selectImage(UIImage())
        let task = Task {
            await flow.recognize(
                extract: { target, lines in
                    withUnsafeCurrentTask { $0?.cancel() }
                    return await target.extract(from: lines)
                },
                using: { _ in .success([previous]) }
            )
        }
        await task.value
        #expect(task.isCancelled)

        let name = try line("みりん")
        await flow.recognize { _ in .success([name]) }
        let next = try #require(reviewing(flow))
        #expect(next.candidates.map(\.source) == [name])
    }

    private func line(_ text: String) throws -> RecognizedTextLine {
        try #require(RecognizedTextLine(text: text, boundingBox: .zero))
    }

    private func reviewing(_ flow: OCRScanFlow) -> OCRCandidateReview? {
        guard case .review(let review) = flow.phase else {
            return nil
        }
        return review
    }
}
