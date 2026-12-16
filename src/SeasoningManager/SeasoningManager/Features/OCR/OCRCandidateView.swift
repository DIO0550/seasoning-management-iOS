import SwiftUI
import UIKit

/// 認識結果を受け取ったときに一度作り、画像と候補をまとめて保持する。
struct OCRCandidateReview {
    enum Action: Equatable {
        case productName(RecognizedTextLine)
        case expiration(Date, source: RecognizedTextLine)
        case retake
        case choosePhoto
        case manualInput
        case cancel
    }

    struct Candidate {
        let id = UUID()
        let number: Int
        let source: RecognizedTextLine
        let labels: String
        let confirmation: Action?

        // Vision は向き補正済みの画像の左下が原点。表示画像の左上を原点に変換する。
        func frame(in size: CGSize) -> CGRect {
            let box = source.boundingBox
            return CGRect(
                x: box.minX * size.width,
                y: (1 - box.maxY) * size.height,
                width: box.width * size.width,
                height: box.height * size.height
            )
        }

        var position: String {
            let box = source.boundingBox
            let vertical = third(box.midY, low: "下段", middle: "中段", high: "上段")
            let horizontal = third(box.midX, low: "左", middle: "中央", high: "右")
            return "\(vertical)・\(horizontal)"
        }

        private func third(_ coordinate: CGFloat, low: String, middle: String, high: String) -> String {
            if coordinate < 1.0 / 3 {
                return low
            }
            return coordinate > 2.0 / 3 ? high : middle
        }
    }

    let image: UIImage
    let candidates: [Candidate]

    init(image: UIImage, productNames: [RecognizedTextLine]) {
        self.image = image
        candidates = productNames.enumerated().map { index, line in
            Candidate(number: index + 1, source: line, labels: "", confirmation: .productName(line))
        }
    }

    init(image: UIImage, expirations: [ExpirationCandidate]) {
        self.image = image
        candidates = expirations.enumerated().map { index, candidate in
            let labels = candidate.labels.map(\.kind.rawValue).joined(separator: "・")
            switch candidate.date {
            case .candidate(let date, let line):
                return Candidate(
                    number: index + 1, source: line, labels: labels, confirmation: .expiration(date, source: line)
                )
            case .needsConfirmation(let line):
                return Candidate(number: index + 1, source: line, labels: labels, confirmation: nil)
            }
        }
    }

    func selection(for id: UUID?) -> Candidate? {
        candidates.first { $0.id == id }
    }

    // 近接する行の枠が選択中の印字を覆わないよう、選択後はその行だけを囲む。
    func outlinedCandidates(selectedID: UUID?) -> [Candidate] {
        guard let selected = selection(for: selectedID) else {
            return candidates
        }
        return [selected]
    }
}

@MainActor
struct OCRCandidateView: View {
    private let review: OCRCandidateReview
    private let onAction: @MainActor (OCRCandidateReview.Action) -> Void

    @State private var selectedID: UUID?

    init(review: OCRCandidateReview, onAction: @escaping @MainActor (OCRCandidateReview.Action) -> Void) {
        self.review = review
        self.onAction = onAction
    }

    var body: some View {
        let selected = review.selection(for: selectedID)

        GeometryReader { proxy in
            VStack(spacing: 0) {
                originalImage
                    .frame(height: proxy.size.height / 3)

                Form {
                    Section("読み取った候補") {
                        if review.candidates.isEmpty {
                            Text("候補がありません。別の画像を使うか、手入力してください。")
                        }
                        ForEach(review.candidates, id: \.id) { candidate in
                            row(candidate, selected: candidate.id == selectedID)
                        }
                    }

                    Button("選んだ候補を確定") {
                        if let confirmation = selected?.confirmation {
                            onAction(confirmation)
                        }
                    }
                    .disabled(selected?.confirmation == nil)

                    Section {
                        Button("再撮影する") { onAction(.retake) }
                        Button("別の写真を選ぶ") { onAction(.choosePhoto) }
                        Button("手入力に戻る") { onAction(.manualInput) }
                        Button("キャンセル", role: .cancel) { onAction(.cancel) }
                    }
                }
            }
        }
        .navigationTitle("読み取り結果の確認")
    }

    private var originalImage: some View {
        Image(uiImage: review.image)
            .resizable()
            .scaledToFit()
            .overlay {
                GeometryReader { proxy in
                    ForEach(review.outlinedCandidates(selectedID: selectedID), id: \.id) { candidate in
                        let rect = candidate.frame(in: proxy.size)
                        let selected = candidate.id == selectedID
                        let lineWidth: CGFloat = selected ? 5 : 3
                        Rectangle()
                            .stroke(.black, lineWidth: lineWidth)
                            .overlay {
                                Rectangle().stroke(selected ? Color.yellow : Color.white, lineWidth: lineWidth - 2)
                            }
                            // 線の内側が印字の端に接するよう、中心を保ったまま各辺を線幅の半分だけ広げる。
                            .frame(width: rect.width + lineWidth, height: rect.height + lineWidth)
                            .position(x: rect.midX, y: rect.midY)
                    }
                }
            }
            .accessibilityHidden(true)
    }

    private func row(_ candidate: OCRCandidateReview.Candidate, selected: Bool) -> some View {
        Button {
            selectedID = candidate.id
        } label: {
            HStack {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .accessibilityHidden(true)
                VStack(alignment: .leading) {
                    Text("候補 \(candidate.number)　\(candidate.position)")
                        .font(.subheadline)
                    if !candidate.labels.isEmpty {
                        Text(candidate.labels)
                            .font(.caption)
                    }
                    Text(candidate.source.text)
                        .foregroundStyle(.primary)
                    if candidate.confirmation == nil {
                        Text("要確認。印字を確認して手入力してください。")
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint("画像上の位置を強調します。")
    }
}
