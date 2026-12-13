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

    // 1画素1ビットで約3MiBに抑え、実際の上限を前後1画素の差で検証する。
    private func monochromeImage(width: Int, height: Int) throws -> UIImage {
        let rowBytes = (width + 7) / 8
        let data = Data(repeating: 0, count: rowBytes * height)
        let provider = try #require(CGDataProvider(data: data as CFData))
        let pixels = try #require(
            CGImage(
                width: width, height: height, bitsPerComponent: 1, bitsPerPixel: 1, bytesPerRow: rowBytes,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
            )
        )
        return UIImage(cgImage: pixels, scale: 2, orientation: .up)
    }

    @Test(arguments: [(4_999, 5_001), (5_000, 5_000)])
    func acceptsImagesJustBelowAndAtPixelLimit(width: Int, height: Int) async throws {
        let source = try monochromeImage(width: width, height: height)
        var analyses = 0
        let recognizer = VisionTextRecognizer { _, _ in
            analyses += 1
            return []
        }

        let result = await recognizer.recognize(source) {}
        #expect(try result.get().isEmpty)
        #expect(analyses == 1)
    }

    @Test func onePixelOverLimitFailsBeforeRecognitionStarts() async throws {
        let source = try monochromeImage(width: 4_901, height: 5_101)
        let recognizer = VisionTextRecognizer { _, _ in
            Issue.record("画素数の上限を超える画像を解析した")
            return []
        }
        let result = await recognizer.recognize(source) { Issue.record("画素数超過で認識開始を通知した") }

        guard case .failure(.imageTooLarge) = result else {
            Issue.record("25,000,001画素の画像を画素数超過として拒否しなかった")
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

    @Test func visionReadsJapaneseAndSmallDateAtTheirUprightPositions() async throws {
        let size = CGSize(width: 1600, height: 2000)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let mirrored = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            // 左右反転して描き、画像の向きを反映すると日本語が左上、日付が右下になる。
            context.cgContext.translateBy(x: size.width, y: 0)
            context.cgContext.scaleBy(x: -1, y: 1)
            ("賞味期限" as NSString).draw(
                at: CGPoint(x: 160, y: 250),
                withAttributes: [.font: UIFont.boldSystemFont(ofSize: 96), .foregroundColor: UIColor.black]
            )
            // 数字の高さは約40画素で画像高の約2%。
            ("2026.09.28" as NSString).draw(
                at: CGPoint(x: 1040, y: 1460),
                withAttributes: [
                    .font: UIFont.systemFont(ofSize: 54, weight: .medium),
                    .foregroundColor: UIColor.black,
                ]
            )
        }
        let pixels = try #require(mirrored.cgImage)
        let source = UIImage(cgImage: pixels, scale: 1, orientation: .upMirrored)

        let result = await VisionTextRecognizer().recognize(source) {}
        let lines = try result.get()
        let label = try #require(lines.first { $0.text == "賞味期限" })
        let date = try #require(lines.first { $0.text == "2026.09.28" })
        #expect(!label.boundingBox.isEmpty)
        #expect(!date.boundingBox.isEmpty)
        #expect(CGRect(x: 0.05, y: 0.75, width: 0.35, height: 0.2).contains(label.boundingBox))
        #expect(CGRect(x: 0.6, y: 0.18, width: 0.3, height: 0.15).contains(date.boundingBox))
    }
}
