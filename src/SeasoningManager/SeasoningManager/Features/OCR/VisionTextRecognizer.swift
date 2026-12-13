import Foundation
import ImageIO
import UIKit
import Vision

nonisolated struct RecognizedTextLine: Equatable, Sendable {
    let text: String
    /// 画像の向きを反映した後の左下を原点とし、幅・高さをそれぞれ1とする矩形。
    let boundingBox: CGRect

    init?(text: String, boundingBox: CGRect) {
        guard !text.allSatisfy(\.isWhitespace) else {
            return nil
        }

        self.text = text
        self.boundingBox = boundingBox
    }
}

nonisolated enum RecognitionFailure: Error, Sendable {
    case invalidImage
    case imageTooLarge
    case analysis(any Error)
    case cancelled
}

nonisolated struct VisionTextRecognizer {
    typealias Observation = (text: String, boundingBox: CGRect)
    typealias Analysis = @MainActor (CGImage, CGImagePropertyOrientation) async throws -> [Observation]

    // 24MPの撮影画像を受け付けつつ、Visionへ渡す画素数を制限する。4バイト/画素なら約95MiB。
    private static let maximumPixelCount = 25_000_000
    private let analyze: Analysis

    init() {
        analyze = { image, orientation in
            try await Self.performRequest(on: image, orientation: orientation)
        }
    }

    init(analyze: @escaping Analysis) {
        self.analyze = analyze
    }

    /// 解析を始める直前に一度通知し、読めた行がなければ空配列を成功として返す。
    @MainActor
    func recognize(
        _ image: UIImage, onRecognizing: @MainActor () -> Void
    ) async -> Result<[RecognizedTextLine], RecognitionFailure> {
        guard !Task.isCancelled else {
            return .failure(.cancelled)
        }
        guard let pixels = image.cgImage, pixels.width > 0, pixels.height > 0,
            let orientation = image.imageOrientation.visionOrientation
        else {
            return .failure(.invalidImage)
        }
        guard pixels.width <= Self.maximumPixelCount / pixels.height else {
            return .failure(.imageTooLarge)
        }

        onRecognizing()
        do {
            try Task.checkCancellation()
            let observations = try await analyze(pixels, orientation)
            try Task.checkCancellation()
            let lines = observations.compactMap { RecognizedTextLine(text: $0.text, boundingBox: $0.boundingBox) }
            return .success(lines)
        } catch {
            guard !Task.isCancelled, !(error is CancellationError) else {
                return .failure(.cancelled)
            }
            return .failure(.analysis(error))
        }
    }

    @concurrent
    private static func performRequest(
        on image: CGImage, orientation: CGImagePropertyOrientation
    ) async throws -> [Observation] {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = [Locale.Language(identifier: "ja-JP"), Locale.Language(identifier: "en-US")]
        // パッケージ全体を写したとき、画像高の約2%しかない期限印字も認識対象にする。
        request.minimumTextHeightFraction = 0.01

        let observations = try await request.perform(on: image, orientation: orientation)
        return observations.map { ($0.transcript, $0.boundingBox.cgRect) }
    }
}

extension UIImage.Orientation {
    // UIKit と Image I/O では同じ向きでも列挙値の番号が異なる。
    fileprivate var visionOrientation: CGImagePropertyOrientation? {
        switch self {
        case .up:
            return .up
        case .down:
            return .down
        case .left:
            return .left
        case .right:
            return .right
        case .upMirrored:
            return .upMirrored
        case .downMirrored:
            return .downMirrored
        case .leftMirrored:
            return .leftMirrored
        case .rightMirrored:
            return .rightMirrored
        @unknown default:
            return nil
        }
    }
}
