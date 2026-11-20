import SwiftUI

private enum TransactionFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case income = "Income"
    case expense = "Expenses"

    var id: String { rawValue }

    func includes(_ transaction: Transaction) -> Bool {
        switch self {
        case .all: true
        case .income: transaction.kind == .income
        case .expense: transaction.kind == .expense
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var store: TransactionStore
    @State private var selectedFilter: TransactionFilter = .all
    @State private var showingAddTransaction = false

    private var visibleTransactions: [Transaction] {
        store.transactions.filter(selectedFilter.includes)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    balanceCard
                    transactionList
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("EasyFin")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingAddTransaction = true
                    } label: {
                        Image(systemName: "plus")
                            .fontWeight(.semibold)
                    }
                    .accessibilityLabel("Add transaction")
                }
            }
            .sheet(isPresented: $showingAddTransaction) {
                AddTransactionView()
            }
        }
        .tint(Color(red: 0.16, green: 0.49, blue: 0.38))
    }

    private var balanceCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("TOTAL BALANCE")
                .font(.caption.weight(.semibold))
                .tracking(1.2)
                .foregroundStyle(.white.opacity(0.75))

            Text(store.balance, format: .currency(code: Locale.current.currency?.identifier ?? "USD"))
                .font(.system(size: 36, weight: .bold, design: .rounded))
                .contentTransition(.numericText())
                .foregroundStyle(.white)

            Label("Your finances, at a glance", systemImage: "sparkle")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.8))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(24)
        .background(
            LinearGradient(
                colors: [Color(red: 0.16, green: 0.49, blue: 0.38), Color(red: 0.10, green: 0.34, blue: 0.29)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
        )
    }

    private var transactionList: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Transactions")
                    .font(.title2.weight(.bold))
                Spacer()
                Text("\(store.transactions.count)")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
            }

            Picker("Filter transactions", selection: $selectedFilter) {
                ForEach(TransactionFilter.allCases) { filter in
                    Text(filter.rawValue).tag(filter)
                }
            }
            .pickerStyle(.segmented)

            if visibleTransactions.isEmpty {
                ContentUnavailableView(
                    store.transactions.isEmpty ? "No transactions yet" : "No matching transactions",
                    systemImage: store.transactions.isEmpty ? "tray" : "line.3.horizontal.decrease.circle",
                    description: Text(
                        store.transactions.isEmpty
                            ? "Add your first income or expense to get started."
                            : "Try another filter to see your activity."
                    )
                )
                .padding(.top, 20)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(visibleTransactions) { transaction in
                        TransactionRow(transaction: transaction)
                        if transaction.id != visibleTransactions.last?.id {
                            Divider().padding(.leading, 60)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .background(.background, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
        }
    }
}

private struct TransactionRow: View {
    let transaction: Transaction

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: transaction.kind == .income ? "arrow.down.left" : "arrow.up.right")
                .font(.headline.weight(.semibold))
                .foregroundStyle(transaction.kind == .income ? .green : .orange)
                .frame(width: 42, height: 42)
                .background(
                    (transaction.kind == .income ? Color.green : Color.orange).opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )

            VStack(alignment: .leading, spacing: 4) {
                Text(transaction.title)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                Text(transaction.date, format: .dateTime.month(.abbreviated).day().year())
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            Text(
                transaction.amount,
                format: .currency(code: Locale.current.currency?.identifier ?? "USD")
                    .sign(strategy: transaction.kind == .income ? .always() : .never)
            )
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(transaction.kind == .income ? .green : .primary)
        }
        .padding(.vertical, 14)
        .accessibilityElement(children: .combine)
    }
}

private struct AddTransactionView: View {
    @EnvironmentObject private var store: TransactionStore
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var amount = ""
    @State private var kind: TransactionKind = .expense
    @State private var date = Date.now

    private var parsedAmount: Decimal? {
        Decimal(string: amount, locale: .current)
    }

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (parsedAmount ?? .zero) > .zero
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Transaction details") {
                    TextField("Description", text: $title)
                        .textInputAutocapitalization(.words)
                    TextField("Amount", text: $amount)
                        .keyboardType(.decimalPad)
                    Picker("Type", selection: $kind) {
                        ForEach(TransactionKind.allCases) { transactionKind in
                            Text(transactionKind.title).tag(transactionKind)
                        }
                    }
                    .pickerStyle(.segmented)
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                }
            }
            .navigationTitle("New transaction")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let parsedAmount else { return }
                        store.add(title: title, amount: parsedAmount, kind: kind, date: date)
                        dismiss()
                    }
                    .disabled(!canSave)
                }
            }
        }
    }
}
