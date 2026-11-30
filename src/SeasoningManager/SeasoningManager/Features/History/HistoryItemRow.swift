import Foundation
import SwiftUI

struct HistoryItemRow: View {
    let productName: String
    let consumedDate: Date?
    let expirationDate: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(productName)
                .font(.headline)

            Group {
                if let date = consumedDate {
                    Text("使い切り日: \(date, format: .dateTime.year().month().day())")
                } else {
                    Text("使い切り日: 未設定")
                }

                if let date = expirationDate {
                    Text("元の賞味期限: \(date, format: .dateTime.year().month().day())")
                } else {
                    Text("元の賞味期限: 未設定")
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}
