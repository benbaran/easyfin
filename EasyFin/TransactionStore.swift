import Foundation
import SwiftUI

@MainActor
final class TransactionStore: ObservableObject {
    @Published private(set) var transactions: [Transaction] = []

    private let storageKey = "easyfin.transactions"

    init() {
        load()
    }

    var balance: Decimal {
        transactions.reduce(into: Decimal.zero) { total, transaction in
            total += transaction.kind == .income ? transaction.amount : -transaction.amount
        }
    }

    func add(title: String, amount: Decimal, kind: TransactionKind, date: Date = .now) {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty, amount > .zero else { return }

        transactions.insert(
            Transaction(title: trimmedTitle, amount: amount, kind: kind, date: date),
            at: 0
        )
        save()
    }

    private func load() {
        guard
            let data = UserDefaults.standard.data(forKey: storageKey),
            let savedTransactions = try? JSONDecoder().decode([Transaction].self, from: data)
        else {
            return
        }
        transactions = savedTransactions.sorted { $0.date > $1.date }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(transactions) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }
}
