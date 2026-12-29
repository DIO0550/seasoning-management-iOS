import Foundation
import Observation
import SwiftUI
import UIKit

@MainActor
@Observable
final class OCRScanFlow {
    nonisolated enum Target: Sendable {
        case productName
        case expiration(timeZone: TimeZone)

        @concurrent
        func extract(from lines: [RecognizedTextLine]) async -> Candidates {
            switch self {
            case .productName:
                return .productNames(ProductNameCandidates.extract(from: lines))
            case .expiration(let timeZone):
                return .expirations(ExpirationCandidates.extract(from: lines, timeZone: timeZone))
            }
        }
    }

    nonisolated enum Candidates: Sendable {
        case productNames([RecognizedTextLine])
        case expirations([ExpirationCandidate])

        @MainActor
        func review(image: UIImage) -> OCRCandidateReview {
            switch self {
            case .productNames(let names):
                return OCRCandidateReview(image: image, productNames: names)
            case .expirations(let dates):
                return OCRCandidateReview(image: image, expirations: dates)
            }
        }
    }

    enum Outcome: Equatable {
        case productName(String)
        case expiration(Date)
        case manualInput
        case cancelled
    }

    enum Phase {
        case source(ScanSourceView.Source?)
        case recognizing(UIImage)
        case review(OCRCandidateReview)
        case failed(RecognitionFailure)
        case finished
    }

    private(set) var phase = Phase.source(nil)
    private let target: Target
    private let onFinish: @MainActor (Outcome) -> Void

    init(target: Target, onFinish: @escaping @MainActor (Outcome) -> Void) {
        self.target = target
        self.onFinish = onFinish
    }

    func selectImage(_ image: UIImage) {
        guard case .source = phase else {
            return
        }
        phase = .recognizing(image)
    }

    func recognize(
        extract: @MainActor (Target, [RecognizedTextLine]) async -> Candidates = { target, lines in
            await target.extract(from: lines)
        },
        using read: @MainActor (UIImage) async -> Result<[RecognizedTextLine], RecognitionFailure>
    ) async {
        guard case .recognizing(let image) = phase, !Task.isCancelled else {
            return
        }

        let result = await read(image)
        guard isCurrent(image) else {
            return
        }

        switch result {
        case .success(let lines):
            let candidates = await extract(target, lines)
            guard isCurrent(image) else {
                return
            }
            phase = .review(candidates.review(image: image))
        case .failure(let failure):
            phase = .failed(failure)
        }
    }

    private func isCurrent(_ image: UIImage) -> Bool {
        guard case .recognizing(let current) = phase else {
            return false
        }
        return !Task.isCancelled && current === image
    }

    func handle(_ action: OCRCandidateReview.Action) {
        switch action {
        case .productName(let line):
            confirm(action, outcome: .productName(line.text))
        case .expiration(let date, _):
            confirm(action, outcome: .expiration(date))
        case .retake:
            retry(.camera)
        case .choosePhoto:
            retry(.photoLibrary)
        case .manualInput:
            finish(.manualInput)
        case .cancel:
            finish(.cancelled)
        }
    }

    private func confirm(_ action: OCRCandidateReview.Action, outcome: Outcome) {
        guard case .review(let review) = phase, review.candidates.contains(where: { $0.confirmation == action }) else {
            return
        }
        finish(outcome)
    }

    private func retry(_ source: ScanSourceView.Source) {
        switch phase {
        case .review, .failed:
            phase = .source(source)
        case .source, .recognizing, .finished:
            break
        }
    }

    private func finish(_ outcome: Outcome) {
        if case .finished = phase {
            return
        }
        phase = .finished
        onFinish(outcome)
    }
}

@MainActor
struct OCRScanView: View {
    @State private var flow: OCRScanFlow

    init(target: OCRScanFlow.Target, onFinish: @escaping @MainActor (OCRScanFlow.Outcome) -> Void) {
        _flow = State(initialValue: OCRScanFlow(target: target, onFinish: onFinish))
    }

    var body: some View {
        switch flow.phase {
        case .source(let source):
            ScanSourceView(initialSource: source, onImageSelected: flow.selectImage) {
                flow.handle(.manualInput)
            }
        case .recognizing:
            Form {
                ProgressView("文字を読み取り中")
                Button("手入力に戻る") { flow.handle(.manualInput) }
                Button("キャンセル", role: .cancel) { flow.handle(.cancel) }
            }
            .task {
                await flow.recognize { image in
                    await VisionTextRecognizer().recognize(image) {}
                }
            }
        case .review(let review):
            OCRCandidateView(review: review, onAction: flow.handle)
        case .failed(let failure):
            Form {
                Text(message(for: failure))
                Button("再撮影する") { flow.handle(.retake) }
                Button("別の写真を選ぶ") { flow.handle(.choosePhoto) }
                Button("手入力に戻る") { flow.handle(.manualInput) }
                Button("キャンセル", role: .cancel) { flow.handle(.cancel) }
            }
            .navigationTitle("読み取りできませんでした")
        case .finished:
            EmptyView()
        }
    }

    private func message(for failure: RecognitionFailure) -> String {
        switch failure {
        case .invalidImage:
            return "画像を開けませんでした。"
        case .imageTooLarge:
            return "画像が大きすぎます。2,500万画素以下の画像を使ってください。"
        case .analysis:
            return "文字を読み取れませんでした。文字がはっきり写るように撮影してください。"
        case .cancelled:
            return "読み取りが中断されました。"
        }
    }
}
