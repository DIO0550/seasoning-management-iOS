import Foundation

nonisolated enum ParsedExpirationDate: Equatable, Sendable {
    case candidate(Date, source: RecognizedTextLine)
    case needsConfirmation(RecognizedTextLine)
}

nonisolated enum ExpirationDateParser {
    /// 行全体が一つの日付のときだけ候補にする。画像と照合できるように元の行は加工しない。
    static func parse(_ line: RecognizedTextLine, timeZone: TimeZone) -> ParsedExpirationDate {
        let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = dateComponents(in: text) else {
            return .needsConfirmation(line)
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone

        guard let date = calendar.date(from: components) else {
            return .needsConfirmation(line)
        }

        // 4月31日などが翌月へ繰り上がっても、印字と異なる日付を候補にしない。
        let actual = calendar.dateComponents([.year, .month, .day], from: date)
        guard actual.year == components.year, actual.month == components.month, actual.day == components.day else {
            return .needsConfirmation(line)
        }

        return .candidate(date, source: line)
    }

    private static func dateComponents(in text: String) -> DateComponents? {
        let match =
            text.wholeMatch(of: #/([0-9]{4})\.([0-9]{2})\.([0-9]{2})/#)
            ?? text.wholeMatch(of: #/([0-9]{4})/([0-9]{2})/([0-9]{2})/#)
            ?? text.wholeMatch(of: #/([0-9]{4})年([0-9]{1,2})月([0-9]{1,2})日/#)
        guard let match, let year = Int(match.1), let month = Int(match.2), let day = Int(match.3) else {
            return nil
        }

        // 改暦前はユリウス暦で解釈されるため、候補はグレゴリオ暦の初日から4桁年の末日までに限る。
        guard (year, month, day) >= (1582, 10, 15) else {
            return nil
        }

        return DateComponents(year: year, month: month, day: day)
    }
}
