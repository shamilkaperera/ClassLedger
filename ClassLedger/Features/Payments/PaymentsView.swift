import SwiftData
import SwiftUI

struct PaymentsView: View {
    @Query(sort: \Payment.recordedAt, order: .reverse) private var payments: [Payment]
    @State private var search = ""
    @State private var status = StatusFilter.all
    @State private var period: Period?
    @State private var showsForm = false

    enum StatusFilter: String, CaseIterable, Identifiable {
        case all = "All", paid = "Paid", reversed = "Reversed"
        var id: String { rawValue }
    }

    var body: some View {
        let shown = filtered
        let days = Dictionary(grouping: shown) { Calendar.ledger.startOfDay(for: $0.recordedAt) }.sorted { $0.key > $1.key }
        NavigationStack {
            List {
                ForEach(days, id: \.key) { day, payments in
                    Section(day.dayText) {
                        ForEach(payments) { payment in NavigationLink(value: payment.id) { PaymentRow(payment: payment) } }
                    }
                }
            }
            .overlay { if shown.isEmpty { emptyState } }
            .navigationTitle("Payments")
            .navigationDestination(for: UUID.self) { PaymentDetailView(paymentID: $0) }
            .searchable(text: $search, prompt: "Student, ID or reference")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { filterMenu }
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink { ReportsView() } label: { Label("Reports", systemImage: "chart.bar") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Record payment", systemImage: "plus") { showsForm = true }
                }
            }
        }
        .sheet(isPresented: $showsForm) { RecordPaymentView() }
    }

    private var filtered: [Payment] {
        let text = search.folded
        let compact = text.replacingOccurrences(of: " ", with: "")
        return payments.filter { payment in
            if status == .paid, payment.isReversed { return false }
            if status == .reversed, !payment.isReversed { return false }
            if let period, payment.periodKey != period.key { return false }
            guard !text.isEmpty else { return true }
            return payment.reference.folded.contains(compact)
                || StudentSearch.matches(query: text, name: payment.studentName, code: payment.studentCode, phones: [])
        }
    }

    private var filterMenu: some View {
        let isFiltering = status != .all || period != nil
        let periods = Set(payments.map(\.periodKey)).sorted(by: >).compactMap(Period.init(key:))
        return Menu {
            Picker("Status", selection: $status) { ForEach(StatusFilter.allCases) { Text($0.rawValue).tag($0) } }
            Picker("Period", selection: $period) {
                Text("All periods").tag(Period?.none)
                ForEach(periods) { Text($0.title).tag(Period?.some($0)) }
            }
            .pickerStyle(.menu)
            if isFiltering {
                Button("Clear filters", systemImage: "xmark") {
                    status = .all
                    period = nil
                }
            }
        } label: {
            Label("Filter", systemImage: isFiltering ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
        }
    }

    @ViewBuilder private var emptyState: some View {
        if !search.trimmed.isEmpty {
            ContentUnavailableView.search(text: search)
        } else if payments.isEmpty {
            ContentUnavailableView {
                Label("No payments yet", systemImage: "creditcard")
            } description: {
                Text("Each confirmed payment gets its own eight-character reference.")
            } actions: {
                Button("Record payment") { showsForm = true }.buttonStyle(.borderedProminent)
            }
        } else {
            ContentUnavailableView("No payments match", systemImage: "line.3.horizontal.decrease.circle",
                                   description: Text("Change or clear the filters."))
        }
    }
}

struct PaymentRow: View {
    let payment: Payment
    var showsStudent = true

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(showsStudent ? payment.studentName : payment.periodTitle).font(.body.weight(.medium))
                Text(showsStudent ? payment.periodTitle : payment.paidAt.dayText).font(.footnote).foregroundStyle(.secondary)
                Text(ReferenceGenerator.display(payment.reference)).font(.footnote.monospaced()).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 6) {
                Text(payment.amountText)
                    .font(.body.weight(.semibold)).monospacedDigit()
                    .strikethrough(payment.isReversed)
                    .foregroundStyle(payment.isReversed ? .secondary : .primary)
                StatusPill(status: payment.isReversed ? .reversed : .paid)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// The receipt, shown after saving and from every payment list.
struct ReceiptCard: View {
    let payment: Payment
    @State private var copied = false

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    Text(payment.amountText)
                        .font(.system(.largeTitle, design: .rounded).weight(.semibold))
                        .monospacedDigit().minimumScaleFactor(0.5).lineLimit(1)
                    Spacer()
                    StatusPill(status: payment.isReversed ? .reversed : .paid)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Payment reference").font(.footnote).foregroundStyle(.secondary)
                    HStack {
                        Text(ReferenceGenerator.display(payment.reference))
                            .font(.system(.title2, design: .monospaced).weight(.semibold))
                            .accessibilityLabel(payment.reference.map(String.init).joined(separator: " "))
                        Spacer()
                        Button(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc") {
                            Clipboard.copy(payment.reference)
                            copied = true
                        }
                        .buttonStyle(.bordered)
                        .sensoryFeedback(.success, trigger: copied) { _, new in new }
                    }
                }
                Divider()
                VStack(spacing: 10) {
                    InfoRow(title: "Student", value: payment.studentName)
                    InfoRow(title: "Student ID", value: payment.studentCode)
                    InfoRow(title: "Period", value: payment.periodTitle)
                    InfoRow(title: "Payment date", value: payment.paidAt.dayText)
                    InfoRow(title: "Class", value: payment.classText)
                    if !payment.note.isEmpty { InfoRow(title: "Note", value: payment.note) }
                }
                .font(.subheadline)
            }
        }
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            copied = false
        }
    }
}

extension Payment {
    var classText: String {
        let names = [batchName, placeName].filter { !$0.isEmpty }
        return names.isEmpty ? "Unassigned" : names.joined(separator: ", ")
    }
}

struct PaymentDetailView: View {
    @Query private var matches: [Payment]
    @State private var showsReversal = false

    init(paymentID: UUID) {
        _matches = Query(filter: #Predicate<Payment> { $0.id == paymentID })
    }

    var body: some View {
        if let payment = matches.first {
            ScrollView {
                VStack(spacing: 16) {
                    ReceiptCard(payment: payment)
                    if payment.isReversed {
                        Card {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Reversed on \(payment.reversedAt?.dayTimeText ?? "")").font(.headline)
                                Text(payment.reversalReason).foregroundStyle(.secondary).textSelection(.enabled)
                            }
                        }
                    } else {
                        Button("Reverse payment", role: .destructive) { showsReversal = true }.padding(.top, 8)
                    }
                    Text("Recorded \(payment.recordedAt.dayTimeText)").font(.footnote).foregroundStyle(.secondary)
                }
                .padding(16)
            }
            .background(Color.canvas)
            .navigationTitle("Payment")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showsReversal) { ReversalView(payment: payment) }
        } else {
            ContentUnavailableView("Payment not found", systemImage: "creditcard.trianglebadge.exclamationmark")
        }
    }
}

private struct ReversalView: View {
    let payment: Payment
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var reason = ""
    @State private var asksToConfirm = false
    @State private var showsIdentity = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    InfoRow(title: "Student", value: payment.studentName)
                    InfoRow(title: "Period", value: payment.periodTitle)
                    InfoRow(title: "Amount", value: payment.amountText)
                }
                Section {
                    TextField("Why is this payment being reversed?", text: $reason, axis: .vertical).lineLimit(3...6)
                } header: {
                    Text("Reason")
                } footer: {
                    Text("The payment stays in the history, marked as reversed, and \(payment.periodTitle) becomes unpaid. A reversal can't be undone, but you can record a new payment.")
                }
            }
            .navigationTitle("Reverse payment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Reverse") { asksToConfirm = true }.disabled(reason.trimmed.count < 5)
                }
            }
            .alert("Reverse \(payment.amountText)?", isPresented: $asksToConfirm) {
                Button("Reverse payment", role: .destructive) { showsIdentity = true }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("\(payment.studentName), \(payment.periodTitle). This can't be undone.")
            }
            .sheet(isPresented: $showsIdentity) {
                ConfirmIdentitySheet(reason: "to reverse this payment") {
                    if attempt($error, { try Ledger(context).reversePayment(payment, reason: reason) }) { dismiss() }
                }
            }
            .errorAlert($error)
        }
    }
}
