import CoreGraphics
import Foundation

nonisolated struct ExpirationCandidate: Equatable, Sendable {
    let date: ParsedExpirationDate
    let labels: [PrintedDateLabel]
}

nonisolated struct PrintedDateLabel: Equatable, Sendable {
    nonisolated enum Kind: String, CaseIterable, Sendable {
        case bestBefore = "賞味期限"
        case manufactured = "製造日"
        case useBy = "消費期限"
        case afterOpening = "開封後"
    }

    let kind: Kind
    let source: RecognizedTextLine

    // 座標同士の加減算で、接する辺や同じ間隔が別の値になる丸め誤差を吸収する。
    fileprivate static let tolerance: CGFloat = 0.000_001

    /// Vision の原点は左下。右隣・直下で、隙間が小さい方の行高以内の印字だけを結び付ける。
    fileprivate func gap(to line: RecognizedTextLine) -> CGFloat? {
        let label = source.boundingBox
        let date = line.boundingBox
        guard !label.isEmpty, !date.isEmpty else {
            return nil
        }

        let limit = min(label.height, date.height) + Self.tolerance
        let nearby = (-Self.tolerance)...limit
        let right = date.minX - label.maxX
        if label.minY < date.maxY, date.minY < label.maxY, nearby.contains(right) {
            return right
        }

        let below = label.minY - date.maxY
        guard label.minX < date.maxX, date.minX < label.maxX, nearby.contains(below) else {
            return nil
        }
        return below
    }
}

nonisolated enum ExpirationCandidates {
    /// 優先順だけを決める。同日でも別の印字は残し、先頭の候補を自動選択しない。
    static func extract(from lines: [RecognizedTextLine], timeZone: TimeZone) -> [ExpirationCandidate] {
        let dates = lines.filter { looksLikeDate($0.text) }
        let labels = lines.compactMap { line -> PrintedDateLabel? in
            let text = line.text.trimmingCharacters(in: separators)
            guard let kind = PrintedDateLabel.Kind(rawValue: text) else {
                return nil
            }
            return PrintedDateLabel(kind: kind, source: line)
        }

        var preferred: [ExpirationCandidate] = []
        var pending: [ExpirationCandidate] = []
        for line in dates {
            let matches = matchingLabels(for: line, among: labels)
            if let date = bestBeforeDate(for: line, labels: matches, dates: dates, timeZone: timeZone) {
                preferred.append(ExpirationCandidate(date: .candidate(date, source: line), labels: matches))
                continue
            }
            pending.append(ExpirationCandidate(date: .needsConfirmation(line), labels: matches))
        }
        return preferred + pending
    }

    private static let separators = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ":："))

    private static func looksLikeDate(_ text: String) -> Bool {
        // 年月だけの印字も残す。区切りが2つある場合は、年や月の読めない桁を補わずに拾う。
        if text.contains(#/[\d?？]{4}\s*[./年／．-]\s*[\d?？O]/#) {
            return true
        }

        if text.contains(#/[\d?？]{2}\s*[./年／．-]\s*[\d?？O]{1,2}\s*[./月／．-]/#) {
            return true
        }

        return text.contains(#/[\d?？]{2}[^\s./年／．-]{2}\s*[./年／．-]\s*\S{1,2}\s*[./月／．-]\s*[\d?？]/#)
    }

    private static func matchingLabels(
        for line: RecognizedTextLine, among labels: [PrintedDateLabel]
    ) -> [PrintedDateLabel] {
        let inline = PrintedDateLabel.Kind.allCases.filter { line.text.contains($0.rawValue) }
        if !inline.isEmpty {
            return inline.map { PrintedDateLabel(kind: $0, source: line) }
        }

        return labels.filter { $0.gap(to: line) != nil }
    }

    private static func bestBeforeDate(
        for line: RecognizedTextLine, labels: [PrintedDateLabel], dates: [RecognizedTextLine], timeZone: TimeZone
    ) -> Date? {
        guard labels.count == 1, let label = labels.first, label.kind == .bestBefore else {
            return nil
        }

        if let gap = label.gap(to: line) {
            // 同じラベルから等距離の印字は選ばない。
            let distances = dates.compactMap { label.gap(to: $0) }
            let contenders = distances.filter { $0 <= gap + PrintedDateLabel.tolerance }
            guard contenders.count == 1 else {
                return nil
            }
        }

        var text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if label.source == line, text.hasPrefix(label.kind.rawValue) {
            text.removeFirst(label.kind.rawValue.count)
            text = String(text.drop { $0.isWhitespace || ":：".contains($0) })
        }

        guard let input = RecognizedTextLine(text: text, boundingBox: line.boundingBox),
            case .candidate(let date, _) = ExpirationDateParser.parse(input, timeZone: timeZone)
        else {
            return nil
        }
        return date
    }
}
