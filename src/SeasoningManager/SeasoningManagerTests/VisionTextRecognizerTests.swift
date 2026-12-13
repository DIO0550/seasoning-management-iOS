import Foundation
import ImageIO
import Testing
import UIKit

@testable import SeasoningManager

@MainActor
struct VisionTextRecognizerTests {
    private func image() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 24, height: 16)).image { _ in }
    }

    @Test func announcesRecognitionBeforeAnalysisAndKeepsTextAtEachPosition() async throws {
        let top = CGRect(x: 0.1, y: 0.8, width: 0.6, height: 0.1)
        let middle = CGRect(x: 0.1, y: 0.5, width: 0.7, height: 0.1)
        let bottom = CGRect(x: 0.3, y: 0.1, width: 0.4, height: 0.2)
        var events: [String] = []
        let recognizer = VisionTextRecognizer { _, _ in
            events.append("解析")
            return [(" しょうゆ ", top), ("　", .zero), ("2026.09.28", middle), (" しょうゆ ", bottom)]
        }

        let result = await recognizer.recognize(image()) { events.append("開始") }
        let lines = try result.get()

        #expect(events == ["開始", "解析"])
        #expect(lines.map(\.text) == [" しょうゆ ", "2026.09.28", " しょうゆ "])
        #expect(lines.map(\.boundingBox) == [top, middle, bottom])
    }

    @Test(arguments: [[String](), ["", " \t\n", "　"]])
    func noReadableTextIsAnEmptySuccess(_ texts: [String]) async throws {
        let recognizer = VisionTextRecognizer { _, _ in
            texts.map { ($0, CGRect.zero) }
        }
        var starts = 0
        let result = await recognizer.recognize(image()) { starts += 1 }

        #expect(starts == 1)
        #expect(try result.get().isEmpty)
    }

    @Test func analysisFailurePreservesTheOriginalError() async {
        let cause = NSError(domain: "TestRecognition", code: 42)
        let recognizer = VisionTextRecognizer { _, _ in throw cause }
        var starts = 0
        let result = await recognizer.recognize(image()) { starts += 1 }

        #expect(starts == 1)
        guard case .failure(.analysis(let error)) = result else {
            Issue.record("解析失敗を文字なしや取消と区別できなかった")
            return
        }
        #expect((error as NSError) === cause)
    }

    @Test func invalidImageDoesNotStartRecognition() async {
        let recognizer = VisionTextRecognizer { _, _ in
            Issue.record("画素を取得できない画像を解析した")
            return []
        }
        let result = await recognizer.recognize(UIImage()) { Issue.record("無効な画像で認識開始を通知した") }

        guard case .failure(.invalidImage) = result else {
            Issue.record("無効な画像を拒否しなかった")
            return
        }
    }

    @Test(arguments: [
        (UIImage.Orientation.up, CGImagePropertyOrientation.up),
        (.down, .down),
        (.left, .left),
        (.right, .right),
        (.upMirrored, .upMirrored),
        (.downMirrored, .downMirrored),
        (.leftMirrored, .leftMirrored),
        (.rightMirrored, .rightMirrored),
    ])
    func forwardsOrientationAndOriginalPixels(
        _ orientation: UIImage.Orientation, _ expected: CGImagePropertyOrientation
    ) async throws {
        let pixels = try #require(image().cgImage)
        let source = UIImage(cgImage: pixels, scale: 2, orientation: orientation)
        var orientations: [CGImagePropertyOrientation] = []
        let recognizer = VisionTextRecognizer { input, direction in
            #expect(input === pixels)
            orientations.append(direction)
            return []
        }

        let result = await recognizer.recognize(source) {}
        #expect(try result.get().isEmpty)
        #expect(orientations == [expected])
    }

    @Test func cancelledRequestDoesNotStartRecognition() async {
        let recognizer = VisionTextRecognizer { _, _ in
            Issue.record("取消済みの画像を解析した")
            return []
        }
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await recognizer.recognize(image()) { Issue.record("取消後に認識開始を通知した") }
        }

        guard case .failure(.cancelled) = await task.value else {
            Issue.record("開始前の取消を通知しなかった")
            return
        }
    }

    @Test func analysisCancellationIsReportedEvenWhenTaskIsActive() async {
        let recognizer = VisionTextRecognizer { _, _ in throw CancellationError() }
        let result = await recognizer.recognize(image()) {}

        #expect(!Task.isCancelled)
        guard case .failure(.cancelled) = result else {
            Issue.record("解析側の取消を解析失敗と区別できなかった")
            return
        }
    }

    @Test func cancellationDiscardsLateSuccess() async {
        let recognizer = VisionTextRecognizer { _, _ in
            withUnsafeCurrentTask { $0?.cancel() }
            return [("塩", CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2))]
        }
        let task = Task { await recognizer.recognize(image()) {} }

        guard case .failure(.cancelled) = await task.value else {
            Issue.record("取消後に届いた結果を破棄しなかった")
            return
        }
    }

    #if !targetEnvironment(simulator)
        @Test func visionReadsTextInUpperHalfOfImage() async throws {
            let size = CGSize(width: 640, height: 400)
            let source = UIGraphicsImageRenderer(size: size).image { context in
                UIColor.white.setFill()
                context.fill(CGRect(origin: .zero, size: size))
                ("SALT" as NSString).draw(
                    at: CGPoint(x: 80, y: 40),
                    withAttributes: [.font: UIFont.boldSystemFont(ofSize: 96), .foregroundColor: UIColor.black]
                )
            }

            let result = await VisionTextRecognizer().recognize(source) {}
            let lines = try result.get()
            let line = try #require(lines.first { $0.text.uppercased().contains("SALT") })
            #expect(!line.boundingBox.isEmpty)
            #expect(line.boundingBox.midY > 0.5)
            #expect(CGRect(x: 0, y: 0, width: 1, height: 1).contains(line.boundingBox))
        }
    #endif
}
