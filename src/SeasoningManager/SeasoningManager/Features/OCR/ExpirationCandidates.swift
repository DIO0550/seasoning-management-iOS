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
    private typealias LabeledLine = (line: RecognizedTextLine, labels: [PrintedDateLabel])

    /// 優先順だけを決める。同日でも別の印字は残し、先頭の候補を自動選択しない。
    static func extract(from lines: [RecognizedTextLine], timeZone: TimeZone) -> [ExpirationCandidate] {
        let labels = lines.compactMap { line -> PrintedDateLabel? in
            let text = line.text.trimmingCharacters(in: separators)
            guard let kind = PrintedDateLabel.Kind(rawValue: text) else {
                return nil
            }
            return PrintedDateLabel(kind: kind, source: line)
        }

        let dates: [LabeledLine] = lines.filter { looksLikeDate($0.text) }.map { line in
            (line, matchingLabels(for: line, among: labels))
        }

        var preferred: [ExpirationCandidate] = []
        var pending: [ExpirationCandidate] = []
        for row in dates {
            if let date = bestBeforeDate(for: row, among: dates, timeZone: timeZone) {
                preferred.append(ExpirationCandidate(date: .candidate(date, source: row.line), labels: row.labels))
                continue
            }
            pending.append(ExpirationCandidate(date: .needsConfirmation(row.line), labels: row.labels))
        }
        return preferred + pending
    }

    private static let separators = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ":："))

    private static func looksLikeDate(_ text: String) -> Bool {
        // 電話番号を除くのは判定時だけ。同じ行に日付もあれば原文全体を残す。
        let value = text.replacing(#/0\d{1,4}\s*-\s*\d{1,4}\s*-\s*\d{4}/#, with: " ")
        if value.contains(#/[\d?？]{4}\s*[./年／．-]\s*[\d?？O]/#) {
            return true
        }

        if value.contains(#/[\d?？]{2}\s*[./年／．-]\s*[\d?？O]{1,2}\s*[./月／．-]/#) {
            return true
        }

        // 年月日の区切りがあれば、読めない月・日の桁も補わずに確認対象とする。
        return value.contains(#/[\d?？]{2}[^\s./年／．-]{2}\s*[./年／．-]\s*\S{1,2}\s*[./月／．-]\s*\S/#)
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
        for row: LabeledLine, among dates: [LabeledLine], timeZone: TimeZone
    ) -> Date? {
        let (line, labels) = row
        guard labels.count == 1, let label = labels.first, label.kind == .bestBefore else {
            return nil
        }

        if let gap = label.gap(to: line) {
            // 他のラベルが付いた印字を除き、同じ賞味期限の候補だけで距離を比べる。
            let related = dates.filter { $0.labels == [label] }
            let distances = related.compactMap { label.gap(to: $0.line) }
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
