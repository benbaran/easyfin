import Foundation

enum TransactionKind: String, CaseIterable, Codable, Identifiable {
    case expense
    case income

    var id: String { rawValue }

    var title: String {
        switch self {
        case .expense: "Expense"
        case .income: "Income"
        }
    }
}

struct Transaction: Identifiable, Codable {
    var id: UUID
    var title: String
    var amount: Decimal
    var kind: TransactionKind
    var date: Date

    init(
        id: UUID = UUID(),
        title: String,
        amount: Decimal,
        kind: TransactionKind,
        date: Date = .now
    ) {
        self.id = id
        self.title = title
        self.amount = amount
        self.kind = kind
        self.date = date
    }
}
