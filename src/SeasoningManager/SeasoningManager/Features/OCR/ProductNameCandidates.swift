import Foundation

nonisolated enum ProductNameCandidates {
    /// 前後の空白は比較時だけ除き、元画像と照合できるように初出の原文と位置を認識順に残す。
    static func extract(from lines: [RecognizedTextLine]) -> [RecognizedTextLine] {
        var seen = Set<String>()

        return lines.filter { line in
            let key = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else {
                return false
            }

            return seen.insert(key).inserted
        }
    }
}
